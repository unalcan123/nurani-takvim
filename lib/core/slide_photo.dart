import 'dart:ui';

import 'package:flutter/material.dart';

import 'image_pipeline.dart';
import 'tv_mode.dart';

/// Bir kullanıcı/asset fotoğrafını, seçilen [PhotoFitMode]'a göre gösteren
/// TEK ortak widget. Hem fotoğraf önizleme/düzenleme diyaloğu
/// (`photo_capture.dart`) hem de gerçek slayt (`SlaytWidget`) bunu
/// kullanır — böylece "önizlemede göründüğü gibi kaydedilir" garantisi
/// koddan gelir, iki ayrı yerde tutarsız yeniden uygulamadan değil.
///
/// [PhotoFitMode.contain]: fotoğrafın tamamı, düz [backgroundColor] üstünde.
/// [PhotoFitMode.fill]: "Arka Planla Doldur" — iki katman: arkada aynı
/// fotoğrafın alanı BoxFit.cover ile kaplayan, bulanıklaştırılmış ve hafif
/// karartılmış düşük-çözünürlüklü bir kopyası; önde fotoğrafın kendisi.
///
/// [maxCrop] > 0 ise (yalnızca fill modunda) ön plan, alanın oranı
/// fotoğrafınkinden farklıysa kenarlarından her yönde en fazla bu oran kadar
/// kırpılarak büyütülür; böylece yatay/dikey ekranda yanlarda veya üstte
/// bulanık bant kalmaz. Kalan fark (varsa) yine bulanık arka planla dolar.
/// 0 ise eski davranış: fotoğrafın tamamı, kırpmasız (contain).
class SlidePhoto extends StatefulWidget {
  const SlidePhoto({
    super.key,
    required this.image,
    required this.mode,
    this.backgroundColor = Colors.black,
    this.maxCrop = 0,
  });

  final ImageProvider image;
  final PhotoFitMode mode;
  final Color backgroundColor;

  /// Her kenardan kırpılabilecek en büyük pay (0..0.5), ör. 0.05 = %5.
  final double maxCrop;

  @override
  State<SlidePhoto> createState() => _SlidePhotoState();
}

class _SlidePhotoState extends State<SlidePhoto> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _aspect; // fotoğrafın en/boy oranı (decode sonrası)

  bool get _wantsCrop => widget.mode == PhotoFitMode.fill && widget.maxCrop > 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(SlidePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image || oldWidget.maxCrop != widget.maxCrop ||
        oldWidget.mode != widget.mode) {
      _aspect = null;
      _resolve();
    }
  }

  void _resolve() {
    _unlisten();
    if (!_wantsCrop) return;
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      final a = info.image.width / info.image.height;
      if (mounted && a != _aspect) setState(() => _aspect = a);
    }, onError: (_, __) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _unlisten() {
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  Widget _image(BoxFit fit) => Image(
        image: widget.image,
        fit: fit,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) =>
            const Center(child: Icon(Icons.image_not_supported_outlined, color: Colors.grey)),
      );

  /// Ön plan: alanın oranına, en fazla [SlidePhoto.maxCrop] kırpma ile
  /// yaklaşan bir kutuda BoxFit.cover. Oran bilinmiyorsa contain.
  Widget _foreground() {
    final imgAspect = _aspect;
    if (!_wantsCrop || imgAspect == null) return _image(BoxFit.contain);
    return LayoutBuilder(builder: (context, c) {
      if (!c.hasBoundedWidth || !c.hasBoundedHeight || c.maxHeight == 0) {
        return _image(BoxFit.contain);
      }
      final slotAspect = c.maxWidth / c.maxHeight;
      // Kırpma yalnızca bir eksende olur: alan daha genişse üst/alt,
      // daha darsa sağ/sol kırpılır. 1 - 2*maxCrop görünür pay demektir.
      final keep = (1 - 2 * widget.maxCrop).clamp(0.0, 1.0);
      final lo = imgAspect * keep; // sağ/sol kırpılınca ulaşılabilen en dar oran
      final hi = imgAspect / keep; // üst/alt kırpılınca ulaşılabilen en geniş oran
      final boxAspect = slotAspect.clamp(lo, hi);
      return Center(
        child: AspectRatio(
          aspectRatio: boxAspect,
          child: ClipRect(child: _image(BoxFit.cover)),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // TV (CPU rendering): no blurred backdrop, it is too heavy without a GPU.
    if (widget.mode == PhotoFitMode.contain || kTvMode) {
      return ColoredBox(color: widget.backgroundColor, child: _image(BoxFit.contain));
    }

    return ColoredBox(
      color: widget.backgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Arka plan: aynı fotoğrafın alanı kaplayan (cover), bulanık ve
          // hafif karartılmış düşük-çözünürlüklü kopyası. `ResizeImage`
          // büyük fotoğraflarda bulanıklaştırmadan önce küçük bir kopya
          // decode eder — hem hızlı hem de blur zaten ayrıntıyı gizlediği
          // için görsel kayıp yaratmaz. Bu katman salt görüntüleme
          // sırasında üretilir; kaydedilen dosyaya asla yazılmaz.
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.decal),
              child: Image(
                image: ResizeImage(widget.image, width: 160),
                fit: BoxFit.cover,
              ),
            ),
          ),
          Container(color: Colors.black.withValues(alpha: 0.32)),
          _foreground(),
        ],
      ),
    );
  }
}
