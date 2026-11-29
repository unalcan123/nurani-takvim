import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tv_image_codec.dart';

/// Opened from the Samsung TV (Tizen) app, which loads the site with
/// `?tv=1`. On web, Flutter's default arrow-key shortcuts scroll instead of
/// moving focus, so a TV remote could not reach any button; in TV mode the
/// arrows move focus between controls, OK/Enter presses the focused one, the
/// home Menü button starts focused and the focused control gets a thick ring.
final bool kTvMode = kIsWeb && Uri.base.queryParameters['tv'] == '1';

/// Thick gold outline on the focused button, visible from the sofa.
ThemeData tvFocusTheme(ThemeData base) {
  const ring = BorderSide(color: Color(0xFFFFC94D), width: 5);
  final side = WidgetStateProperty.resolveWith<BorderSide?>(
      (s) => s.contains(WidgetState.focused) ? ring : null);
  ButtonStyle withRing(ButtonStyle? style) =>
      (style ?? const ButtonStyle()).copyWith(side: side);
  return base.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: withRing(base.filledButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: withRing(base.elevatedButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: withRing(base.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: withRing(base.textButtonTheme.style)),
    iconButtonTheme: IconButtonThemeData(style: withRing(base.iconButtonTheme.style)),
    focusColor: const Color(0x66FFC94D),
  );
}

/// On page load nothing has focus, so the first arrow press has nothing to
/// move from (Flutter then just drops it). The first arrow press instead
/// focuses the first control; after that the normal directional shortcuts
/// take over.
void installTvRemoteFocusStart() {
  final arrows = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };
  HardwareKeyboard.instance.addHandler((event) {
    if (event is! KeyDownEvent || !arrows.contains(event.logicalKey)) return false;
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) {
      (focus ?? FocusManager.instance.rootScope).nextFocus();
      return true;
    }
    return false;
  });
}

/// On the TV, wraps an asset or in-memory image so it is decoded by
/// [tvDecodeImage] (CPU, downscaled) instead of the browser's GPU path, which
/// draws nothing there. Anywhere else (and for other providers) returns
/// [provider] unchanged.
ImageProvider tvSafeImage(ImageProvider provider) {
  if (!kTvMode || provider is _TvImage) return provider;
  if (provider is AssetImage || provider is MemoryImage) return _TvImage(provider);
  return provider;
}

class _TvImage extends ImageProvider<_TvImage> {
  const _TvImage(this.inner);
  final ImageProvider inner;

  @override
  Future<_TvImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_TvImage>(this);

  Future<Uint8List> _bytes() async {
    final p = inner;
    if (p is MemoryImage) return p.bytes;
    final key = await (p as AssetImage).obtainKey(ImageConfiguration.empty);
    final data = await key.bundle.load(key.name);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  @override
  ImageStreamCompleter loadImage(_TvImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load());

  Future<ImageInfo> _load() async {
    final codec = await tvDecodeImage(await _bytes());
    final frame = await codec.getNextFrame();
    return ImageInfo(image: frame.image);
  }

  @override
  bool operator ==(Object other) => other is _TvImage && other.inner == inner;

  @override
  int get hashCode => Object.hash(_TvImage, inner);
}
