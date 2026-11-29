import 'dart:typed_data';
import 'dart:ui' as ui;

/// Only used on web (TV mode); never called on native platforms.
Future<ui.Codec> tvDecodeImage(Uint8List bytes, {int maxSide = 1280}) =>
    throw UnsupportedError('tvDecodeImage is web-only');
