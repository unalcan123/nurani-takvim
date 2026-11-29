import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/image_pipeline.dart';
import '../../../core/platform_file_ops.dart';
import '../../../core/audio_manager.dart';
import '../../../core/slide_photo.dart';
import '../../../core/tv_mode.dart';
import '../../../theme.dart';
import '../../settings/data/image_categories.dart';
import '../../settings/presentation/alert_settings_controller.dart';
import '../../settings/presentation/slide_settings_page.dart';

// ─────────────────────────────────────────────────────────
// ✅ HAKİKAT DAMLALARI – VERİ MODELİ
// ─────────────────────────────────────────────────────────
class SlideItem {
  final int image;
  final String category;
  final String title;
  final String source;
  final String date;
  final String text;

  SlideItem({
    required this.image,
    required this.category,
    required this.title,
    required this.source,
    required this.date,
    required this.text,
  });

  factory SlideItem.fromJson(Map<String, dynamic> json) {
    return SlideItem(
      image: json['image'] ?? 1,
      category: json['category'] ?? '',
      title: json['title'] ?? '',
      source: json['source'] ?? '',
      date: json['date'] ?? '',
      text: json['text'] ?? '',
    );
  }
}

class SlaytWidget extends ConsumerStatefulWidget {
  final double height;
  final Color backgroundColor;
  final int currentIndex;
  final Function(int)? onPageChanged;
  final List<String>? userImages;

  final bool hideOnPortrait;

  /// Tam ekran butonu gösterilsin mi?
  final bool showFullscreenButton;

  /// Resme tıklanınca slayt ayarları açılsın mı?
  final bool enableSettingsTap;

  /// Hazır fotoğrafların çevresindeki boşluğu bulanık arka planla doldurur.
  final bool fillAssetPhotoBackground;

  /// Fotoğrafların altına "Hakikat Damlaları"ndan bir sözü altyazı gibi yazar.
  /// Üzerinde zaten yazı olan görsellerde (`slideshow_text_images.json`)
  /// gösterilmez.
  final bool showQuoteCaptions;

  const SlaytWidget({
    super.key,
    this.userImages,
    required this.height,
    this.backgroundColor = tvBgDark,
    this.currentIndex = 0,
    this.onPageChanged,
    this.hideOnPortrait = false,
    this.showFullscreenButton = true,
    this.enableSettingsTap = true,
    this.fillAssetPhotoBackground = false,
    this.showQuoteCaptions = false,
  });

  @override
  ConsumerState<SlaytWidget> createState() => _SlaytWidgetState();
}

class _SlaytWidgetState extends ConsumerState<SlaytWidget> {
  List<SlideImageRef> assetImages = [];
  List<SlideImageRef> userImages = [];
  List<SlideItem> hakikatSlides = [];
  bool isLoading = true;

  /// Altyazı sözleri (Hakikat Damlaları) ve üzerinde yazı olan görseller.
  List<String> _captionQuotes = [];
  Set<String> _textImages = {};

  int _initialPage = 0;
  bool _initialPageLoaded = false;

  // ✅ Web storage (IndexedDB) - Hive box
  Box? get _webBox {
    const boxName = 'web_user_images';
    return Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;
  }

  final CarouselSliderController _carouselController = CarouselSliderController();

  // ✅ listenManual subscription — dispose'da kapatılacak
  ProviderSubscription? _settingsSub;

  // ✅ Aktif image stream listener (eski listener temizliği için)
  ImageStream? _activeStream;
  ImageStreamListener? _activeListener;

  String _getEffectiveCategory(String category) {
    return normalizeImageCategory(category);
  }

  String _webKey(String category) {
    final cat = _getEffectiveCategory(category);
    return 'userImages_$cat';
  }

  /// ✅ WEB: Oku — her kayıt hem baytları hem de kayıtlı görüntüleme
  /// tercihini (bkz. [decodeWebPhotoEntry]) taşır.
  Future<List<SlideImageRef>> _loadUserImagesWeb(String category) async {
    final box = _webBox;
    if (box == null) return [];
    final key = _webKey(category);
    final List list = (box.get(key) as List?) ?? [];
    final refs = <SlideImageRef>[];
    for (final raw in list) {
      final entry = decodeWebPhotoEntry(raw);
      refs.add(SlideImageRef('base64:${base64Encode(entry.bytes)}', entry.mode));
    }
    return refs;
  }

  String _pageKey(String category) {
    final cat = _getEffectiveCategory(category);
    return 'slayt_last_index_$cat';
  }

  Future<void> _loadLastPage(String category) async {
    final sp = await SharedPreferences.getInstance();
    final saved = sp.getInt(_pageKey(category)) ?? 0;

    if (!mounted) return;
    setState(() {
      _initialPage = saved;
      _initialPageLoaded = true;
    });
  }

  Future<void> _saveLastPage(String category, int index) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_pageKey(category), index);
  }

  List<SlideImageRef> _getAllImages(String category) {
    final cat = _getEffectiveCategory(category);
    if (cat == hakikatCategoryId) return []; // hakikat slides use hakikatSlides list
    if (cat == userPhotosCategoryId) return userImages;
    return [...assetImages, ...userImages];
  }

  @override
  void initState() {
    super.initState();

    // ✅ İlk yükleme
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final category = ref.read(alertSettingsProvider).slideCategory;
      await _loadLastPage(category);
      if (widget.showQuoteCaptions) await _loadCaptionData();
      await _loadAllImages(category);
    });

    // ✅ Ayar değişince yeniden yükle (subscription saklanıyor)
    _settingsSub = ref.listenManual(alertSettingsProvider, (prev, next) async {
      if (prev == null) return;

      if (prev.slideCategory != next.slideCategory ||
          prev.lastUpdate != next.lastUpdate) {
        setState(() => _initialPageLoaded = false);
        await _loadLastPage(next.slideCategory);
        await _loadAllImages(next.slideCategory);
      }
    });
  }

  @override
  void dispose() {
    _settingsSub?.close();
    // ✅ Aktif image stream listener'ını temizle
    if (_activeStream != null && _activeListener != null) {
      _activeStream!.removeListener(_activeListener!);
    }
    super.dispose();
  }

  Future<void> _loadAllImages(String category) async {
    if (!mounted) return;
    setState(() => isLoading = true);

    // Bu, yeni/düzenlenmiş fotoğrafların görünür olmasını GARANTİ EDEN tek
    // yer olmalı — bkz. [_getImageProvider] dokümantasyonu. Saniyelik
    // yeniden çizimlerde bu metod çağrılMAZ, yalnızca kategori değişiminde
    // veya kaydedilen bir düzenlemede (`lastUpdate` artışı) çağrılır.
    _imageProviderCache.clear();

    final cat = _getEffectiveCategory(category);

    if (cat == hakikatCategoryId) {
      // Sadece hakikat slaytları yükle
      assetImages = [];
      userImages = [];
      await _loadHakikatSlides();
    } else if (cat == karisikCategoryId) {
      // Hem foto hem hakikat slaytları yükle
      await _loadAssetImages('all');
      await _loadUserImages('all');
      await _loadHakikatSlides();
    } else {
      hakikatSlides = [];
      if (cat != userPhotosCategoryId) {
        await _loadAssetImages(category);
      } else {
        assetImages = [];
      }
      await _loadUserImages(category);
    }

    if (mounted) setState(() => isLoading = false);

    // İlk sayfa (ve onun bir sonrakisi) hazır olsun ki otomatik oynatma
    // ilk geçişinde de boş/siyah bir kare görünmesin.
    if (cat != hakikatCategoryId) {
      final images = _getAllImages(category);
      for (final ref in images.take(2)) {
        _precacheImageRef(ref);
      }
    }
  }

  /// [ref]'in görüntü sağlayıcısını (bkz. [_getImageProvider] — önbellekli,
  /// kararlı kimlikli) önceden çözümletir. `context` henüz mount edilmemiş
  /// veya widget artık ağaçta değilse sessizce yoksayar.
  void _precacheImageRef(SlideImageRef ref) {
    if (!mounted) return;
    // AssetImage/MemoryImage/FileImage hepsi precacheImage ile uyumludur;
    // hata (ör. bozuk dosya) burada sessizce yutulur — kullanıcıya asıl
    // gösterim anında zaten errorBuilder ile bildirilir.
    precacheImage(_getImageProvider(ref.ref), context).catchError((_) {});
  }

  Future<void> _loadCaptionData() async {
    try {
      final List<dynamic> slides =
          json.decode(await rootBundle.loadString('assets/data/slides.json'));
      final quotes = slides
          .map((e) => (e['text'] ?? '').toString().trim())
          .where((t) => t.isNotEmpty && t.length <= 160)
          .toList();
      final List<dynamic> textImgs = json.decode(
          await rootBundle.loadString('assets/data/slideshow_text_images.json'));
      if (mounted) {
        setState(() {
          _captionQuotes = quotes;
          _textImages = textImgs.cast<String>().toSet();
        });
      }
    } catch (e) {
      debugPrint('Altyazı sözleri yükleme hatası: $e');
    }
  }

  /// [index]. slayt için sabit (her açılışta aynı) ama dağınık bir söz seçer.
  String? _captionFor(SlideImageRef imageRef, int index) {
    if (!widget.showQuoteCaptions || _captionQuotes.isEmpty) return null;
    if (_textImages.contains(imageRef.ref)) return null;
    return _captionQuotes[(index * 7919 + 13) % _captionQuotes.length];
  }

  Future<void> _loadHakikatSlides() async {
    try {
      final jsonString =
          await rootBundle.loadString('assets/data/slides.json');
      final List<dynamic> jsonList = json.decode(jsonString);
      final loaded = jsonList.map((e) => SlideItem.fromJson(e)).toList();
      if (mounted) setState(() => hakikatSlides = loaded);
    } catch (e) {
      debugPrint('Hakikat slaytları yükleme hatası: $e');
      if (mounted) setState(() => hakikatSlides = []);
    }
  }

  Future<void> _loadAssetImages(String category) async {
    try {
      final assetPaths = await _loadAssetPaths();

      final cat = _getEffectiveCategory(category);
      // "Tümü" (all), her kategori klasörünün TEK bir birleşimidir — kendi
      // fiziksel `assets/images/all/` klasörü (genel/hero görselleri) de bu
      // birleşimin doğal bir parçasıdır. Her görsel asset manifestinde zaten
      // yalnızca bir kez bulunduğu için (tek dosya = tek kayıt) aynı görsel
      // iki kez listelenmez.
      final assetFolders = <String>['assets/images/$cat/'];

      // Asset görselleri özenle küratörlüğü yapılmış, uygulamayla birlikte
      // dağıtılan görsellerdir — her zaman tam gösterim (contain) ile
      // sunulur; kullanıcının fotoğraf bazlı sığdır/doldur tercihi yalnızca
      // kendi eklediği fotoğraflar için anlamlıdır.
      final images = assetPaths.where((key) {
        final k = key.toLowerCase();
        final okFolder = cat == 'all' ? k.startsWith('assets/images/') : assetFolders.any(k.contains);
        final okExt = k.endsWith('.jpg') ||
            k.endsWith('.jpeg') ||
            k.endsWith('.png') ||
            k.endsWith('.webp');
        return okFolder && okExt;
      }).map((path) => SlideImageRef(
        path,
        widget.fillAssetPhotoBackground ? PhotoFitMode.fill : PhotoFitMode.contain,
      )).toList()
        // Ada göre sıralı: "X.jpg" (Arapçası) hemen ardından "X_meal.jpg"
        // (meali) gelir.
        ..sort((a, b) => a.ref.compareTo(b.ref));

      if (mounted) setState(() => assetImages = images);
    } catch (e) {
      debugPrint("Asset yükleme hatası: $e");
    }
  }

  Future<List<String>> _loadAssetPaths() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest.listAssets();
  }

  Future<void> _loadUserImages(String category) async {
    try {
      if (kIsWeb) {
        final imgs = await _loadUserImagesWeb(category);
        if (mounted) setState(() => userImages = imgs);
        return;
      }

      final cat = _getEffectiveCategory(category);
      final imageFiles = await listUserImagePaths(cat);
      final refs = <SlideImageRef>[];
      for (final path in imageFiles) {
        refs.add(SlideImageRef(path, await readMobilePhotoMode(path)));
      }

      if (mounted) setState(() => userImages = refs);
    } catch (e) {
      debugPrint("Kullanıcı resimleri yükleme hatası: $e");
    }
  }

  /// [ref] başına TEK bir [ImageProvider] örneği tutar. Bu, geri sayımın
  /// saniyelik güncellemesinin (üst widget'ı — Dashboard — her saniye
  /// yeniden derlemesi) bu widget'ın da `build()`'ini her saniye yeniden
  /// çalıştırmasından kaynaklanan bir titremeyi (flicker) önlemek için
  /// KRİTİKTİR:
  ///
  /// `base64:...` referansları için önceki kod her çağrıda
  /// `base64Decode` çalıştırıp YENİ bir `Uint8List` ile YENİ bir
  /// `MemoryImage` döndürüyordu. `MemoryImage.==` baytları REFERANS
  /// eşitliğiyle karşılaştırır (`Uint8List` içerik eşitliği yapmaz) — bu
  /// yüzden her saniye "farklı" bir görüntü sağlayıcı üretilmiş oluyordu.
  /// Flutter bunu gerçekten farklı bir görüntü sanıp yeniden çözümlüyor,
  /// bu da her saniye kısa bir boş/yeniden-çizim anına (titreme) yol
  /// açıyordu. Asset/dosya yollarının aksine (bunlar zaten `String` bazlı
  /// değer eşitliğine sahiptir) yalnızca base64 (kullanıcı fotoğrafları,
  /// web) bundan etkileniyordu — "Benim Fotoğraflarım" dışındaki
  /// kategorilerde sorun görünmemesinin nedeni budur.
  ///
  /// Önbellek (bkz. [ImageProviderCache], `core/image_pipeline.dart` —
  /// bağımsız olarak birim testi yapılabilir) yalnızca [_loadAllImages]
  /// her gerçekten yeniden yüklendiğinde (kategori değişimi veya
  /// kaydedilen bir düzenleme — `lastUpdate` artışı) temizlenir;
  /// saniyelik yeniden çizimlerde ASLA temizlenmez. Böylece düzenlenen
  /// fotoğraflar bir sonraki yüklemede güncel içerikle görünür, ama iki
  /// yükleme arasında aynı fotoğraf hep aynı sağlayıcı nesnesini
  /// (dolayısıyla aynı çözümlenmiş görüntüyü) kullanır.
  final ImageProviderCache _imageProviderCache = ImageProviderCache();

  ImageProvider _getImageProvider(String path) {
    return _imageProviderCache.get(path, () => tvSafeImage(_resolveImageProvider(path)));
  }

  ImageProvider _resolveImageProvider(String path) {
    final p = path.toLowerCase();

    if (p.startsWith('base64:')) {
      final b64 = path.substring('base64:'.length);
      final bytes = base64Decode(b64);
      return MemoryImage(Uint8List.fromList(bytes));
    }

    if (p.startsWith('assets/')) return AssetImage(path);

    if (kIsWeb) return NetworkImage(path);
    return localFileImageProvider(path);
  }

  // ─────────────────────────────────────────────────────────
  // ✅ KARİŞIK MOD: image + hakikat slide listesi oluştur
  // ─────────────────────────────────────────────────────────
  /// Karışık modda kullanılacak birleşik item sayısını döndür.
  int _getMixedItemCount() {
    return _getAllImages('karisik').length + hakikatSlides.length;
  }

  /// Karışık modda index'e göre widget döndür.
  Widget _buildMixedItem(int index, double height) {
    final images = _getAllImages('karisik');
    // Strateji: sırayla image, hakikat, image, hakikat ...
    // Image listesi ve hakikat listesi iç içe geçirilir.
    final totalImages = images.length;
    final totalHakikat = hakikatSlides.length;
    final total = totalImages + totalHakikat;
    if (total == 0) return const SizedBox.shrink();

    // Interleave: her 2-3 image slide arasına 1 hakikat koy
    if (totalHakikat == 0) {
      // Sadece image
      final imgIdx = index % totalImages;
      return _buildImageSlide(images[imgIdx], height);
    }
    if (totalImages == 0) {
      // Sadece hakikat
      final hIdx = index % totalHakikat;
      return _HakikatSlideCard(item: hakikatSlides[hIdx]);
    }

    // Interleave: ratio'ya göre dağıt
    final ratio = totalImages / totalHakikat;
    final step = (ratio + 1).floor(); // her step adımda 1 hakikat
    if (step > 0 && (index + 1) % (step + 1) == 0) {
      // hakikat slide
      final hIdx = (index ~/ (step + 1)) % totalHakikat;
      return _HakikatSlideCard(item: hakikatSlides[hIdx]);
    } else {
      // image slide
      final offset = index ~/ (step + 1); // kaç hakikat geçildi
      final imgIdx = (index - offset) % totalImages;
      return _buildImageSlide(images[imgIdx], height, index: index);
    }
  }

  Widget _buildImageSlide(SlideImageRef imageRef, double height, {int index = 0}) {
    // Uygulamayla gelen resimler alanı doldursun diye kenarlarından biraz
    // kırpılabilir: yazısız fotoğraflar tamamen doldurur (%25'e kadar),
    // yazılılar yazı kesilmesin diye en fazla %5. Kullanıcı fotoğrafları
    // kırpılmaz.
    final isAsset = imageRef.ref.startsWith('assets/');
    final photo = SlidePhoto(
      image: _getImageProvider(imageRef.ref),
      mode: imageRef.mode,
      backgroundColor: widget.backgroundColor,
      maxCrop: !isAsset ? 0 : (_textImages.contains(imageRef.ref) ? 0.05 : 0.25),
    );
    final caption = _captionFor(imageRef, index);
    return ClipRect(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: caption == null
            ? photo
            : Stack(
                fit: StackFit.expand,
                children: [
                  photo,
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _QuoteCaption(text: caption, height: height),
                  ),
                ],
              ),
      ),
    );
  }

  void _showSlideSettingsSheet(BuildContext context, WidgetRef ref) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final settings = ref.read(alertSettingsProvider);
    final controller = ref.read(alertSettingsProvider.notifier);
    final fullCategoryMap = <String, String>{
      for (final c in imageCategories) c.id: c.label,
      hakikatCategoryId: 'Hakikat Damlaları',
      karisikCategoryId: 'Karışık (Foto + Hakikat)',
      userPhotosCategoryId: 'Benim Fotoğraflarım',
      ...settings.userCategories,
    };
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: BoxConstraints(maxWidth: isLandscape ? 440 : 560),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final current = ref.watch(alertSettingsProvider);
            return SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Slayt Ayarları',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Text('Kategori', style: Theme.of(ctx).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: fullCategoryMap.entries.map((e) {
                          final selected =
                              normalizeImageCategory(current.slideCategory) == e.key;
                          return ChoiceChip(
                            label: Text(e.value),
                            selected: selected,
                            onSelected: (_) async {
                              await controller.setSlideCategory(e.key);
                              setSheetState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text('Değişim süresi', style: Theme.of(ctx).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [5, 10, 15, 20, 30, 45, 60].map((s) {
                          return ChoiceChip(
                            label: Text('$s sn'),
                            selected: current.slideDuration == s,
                            onSelected: (_) async {
                              await controller.setSlideDuration(s);
                              setSheetState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(sheetContext).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const FullScreenSlaytPage(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.fullscreen),
                              label: const Text('Tam ekran'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.of(sheetContext).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const SlideSettingsPage(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.settings),
                              label: const Text('Tüm ayarlar'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // ✅ Portrait'te slaytı gizle (geri sayım tek başına kalsın)
    final isPortrait = MediaQuery.of(context).orientation == Orientation.portrait;
    if (widget.hideOnPortrait && isPortrait) {
      return const SizedBox.shrink();
    }

    final adhanActive = ref.watch(adhanActiveProvider);
    final settings = ref.watch(alertSettingsProvider);
    final category = settings.slideCategory;
    final allImages = _getAllImages(category);
    final effectiveCategory = _getEffectiveCategory(category);
    final isHakikat = effectiveCategory == hakikatCategoryId;
    final isKarisik = effectiveCategory == karisikCategoryId;

    // Toplam item sayısını belirle
    int totalItems;
    if (isHakikat) {
      totalItems = hakikatSlides.length;
    } else if (isKarisik) {
      totalItems = _getMixedItemCount();
    } else {
      totalItems = allImages.length;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final actualHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : (widget.height > 0 ? widget.height : MediaQuery.sizeOf(context).height);

        final safeInitialPage =
        (totalItems > 0 && _initialPage < totalItems) ? _initialPage : 0;

        final Widget content;

        if (isLoading || !_initialPageLoaded) {
          content = const Center(
              child: CircularProgressIndicator(color: Colors.white));
        } else if (totalItems > 0) {
          content = CarouselSlider.builder(
            key: ValueKey(
              '${category}_${settings.lastUpdate}_${totalItems}_$safeInitialPage',
            ),
            carouselController: _carouselController,
            itemCount: totalItems,
            itemBuilder: (context, index, realIdx) {
              if (isHakikat) {
                return _HakikatSlideCard(item: hakikatSlides[index]);
              } else if (isKarisik) {
                return _buildMixedItem(index, actualHeight);
              } else {
                return _buildImageSlide(allImages[index], actualHeight, index: index);
              }
            },
            options: CarouselOptions(
              height: actualHeight,
              viewportFraction: 1.0,
              initialPage: safeInitialPage,
              enlargeCenterPage: false,
              autoPlay: totalItems > 1 && !adhanActive,
              autoPlayInterval: Duration(
                seconds: settings.slideDuration > 0
                    ? settings.slideDuration
                    : 15,
              ),
              autoPlayAnimationDuration:
                  const Duration(milliseconds: 1200),
              scrollPhysics: const NeverScrollableScrollPhysics(),
              onPageChanged: (i, reason) {
                widget.onPageChanged?.call(i);
                _saveLastPage(category, i);
                // Sıradaki fotoğrafı şimdiden çözümle — kullanıcı/otomatik
                // geçiş oraya varana kadar hazır olsun, boş/siyah kare
                // görünmesin. Karışık modda (hakikat kartlarıyla iç içe)
                // hangi index'in bir fotoğraf olacağı basit değil; sadece
                // düz fotoğraf kategorilerinde (asıl hata raporunun konusu)
                // önden yükleriz.
                if (!isHakikat && !isKarisik && allImages.isNotEmpty) {
                  final nextIndex = (i + 1) % allImages.length;
                  _precacheImageRef(allImages[nextIndex]);
                }
              },
            ),
          );
        } else {
          content = Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.image_not_supported_outlined,
                    color: Colors.white24, size: 48),
                const SizedBox(height: 8),
                Text(
                  "Görsel bulunamadı: $category",
                  style: const TextStyle(color: Colors.white38),
                ),
              ],
            ),
          );
        }

        return Container(
          color: widget.backgroundColor,
          width: double.infinity,
          height: actualHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: widget.enableSettingsTap
                    ? GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _showSlideSettingsSheet(context, ref),
                        child: content,
                      )
                    : content,
              ),
              // ✅ Tam ekran butonu
              if (widget.showFullscreenButton && totalItems > 0 && !isLoading)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const FullScreenSlaytPage(),
                          ),
                        );
                      },
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(8),
                        child: const Icon(
                          Icons.fullscreen,
                          color: Colors.white70,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────
// ✅ HAKİKAT DAMLALARI SLIDE KARTI
// ─────────────────────────────────────────────────────────
/// Fotoğrafın altında, altyazı gibi duran "Hakikat Damlaları" sözü.
class _QuoteCaption extends StatelessWidget {
  const _QuoteCaption({required this.text, required this.height});

  final String text;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fontSize = (height * 0.05).clamp(12.0, 24.0);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xB3000000)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(fontSize * 1.2, fontSize * 2.2, fontSize * 1.2, fontSize * 0.9),
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            height: 1.3,
            fontWeight: FontWeight.w500,
            shadows: const [Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(0, 1))],
          ),
        ),
      ),
    );
  }
}

class _HakikatSlideCard extends StatelessWidget {
  const _HakikatSlideCard({required this.item});
  final SlideItem item;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    // Söz, resmin altında altyazı gibi durur: resim görünür kalır, alt
    // kısımda yumuşak bir karartma üzerinde ortalanmış metin (en çok ~1/3 yükseklik).
    final padding = (c.maxWidth * .04).clamp(14.0, 48.0);
    final fontSize = (c.maxHeight * .055).clamp(14.0, 34.0);
    return Stack(fit: StackFit.expand, children: [
      Image(image: tvSafeImage(AssetImage('assets/images/all/img_${item.image}.jpg')), fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF24312D))),
      Positioned(
        left: 0, right: 0, bottom: 0,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0x99000000), Color(0xCC000000)],
              stops: [0.0, 0.35, 1.0],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(padding, fontSize * 2.0, padding, fontSize * 0.8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: c.maxHeight * .36),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: c.maxWidth - 2 * padding,
                  child: Text(item.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: fontSize, height: 1.35,
                      fontWeight: FontWeight.w500, color: Colors.white,
                      shadows: const [Shadow(color: Colors.black, blurRadius: 6, offset: Offset(0, 1))])),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  });
}

// ─────────────────────────────────────────────────────────
// ✅ TAM EKRAN SLAYT SAYFASI
// ─────────────────────────────────────────────────────────

class FullScreenSlaytPage extends ConsumerStatefulWidget {
  const FullScreenSlaytPage({super.key});

  @override
  ConsumerState<FullScreenSlaytPage> createState() =>
      _FullScreenSlaytPageState();
}

class _FullScreenSlaytPageState extends ConsumerState<FullScreenSlaytPage> {
  bool _showOverlay = true;

  @override
  void initState() {
    super.initState();
    // Tam ekran immersive mod (native & web)
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    // ✅ Web'de JavaScript Fullscreen API çağır
    if (kIsWeb) {
      _enterWebFullscreen();
    }

    // 3 saniye sonra overlay'i gizle
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  /// Web Fullscreen API — adres çubuğunu tamamen gizler
  void _enterWebFullscreen() {
    try {
      // dart:js_interop kullanmadan, services üzerinden çağırabiliriz
      // Ama en basit yol: HTML element requestFullscreen
      _callJsFullscreen(true);
    } catch (e) {
      debugPrint('Web fullscreen hatası: $e');
    }
  }

  void _exitWebFullscreen() {
    try {
      _callJsFullscreen(false);
    } catch (e) {
      debugPrint('Web exitFullscreen hatası: $e');
    }
  }

  /// Platform-safe JS fullscreen call
  void _callJsFullscreen(bool enter) {
    // Bu işlem web_fullscreen_stub.dart / web_fullscreen_web.dart ile yapılır
    // Ama basit çözüm: sadece SystemChrome kullan (Flutter web'de de çalışır)
    if (enter) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  @override
  void dispose() {
    if (kIsWeb) {
      _exitWebFullscreen();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    if (_showOverlay) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showOverlay = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    return Scaffold(
      backgroundColor: tvBgDark,
      body: GestureDetector(
        onTap: _toggleOverlay,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Slayt — tam ekran
            Positioned.fill(
              child: SlaytWidget(
                height: screenSize.height,
                showFullscreenButton: false,
                enableSettingsTap: false,
              ),
            ),

            // Kapat butonu (sağ üst)
            Positioned(
              top: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _showOverlay ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 300),
                child: IgnorePointer(
                  ignoring: !_showOverlay,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.6),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: const Icon(
                              Icons.fullscreen_exit,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
