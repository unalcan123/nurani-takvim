/// Decodes images for the Samsung TV app, which has no usable WebGL.
///
/// Flutter web normally lets the browser decode an image and hands the result
/// to CanvasKit as a GPU texture; in CPU-only rendering such images are never
/// drawn (photos stay blank). Here the browser's plain 2D canvas decodes and
/// downscales the image to raw RGBA pixels, which CanvasKit can draw on the
/// CPU. Raw `dart:js_interop` only, like `web_sensors_web.dart`.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<ui.Codec> tvDecodeImage(Uint8List bytes, {int maxSide = 1280}) async {
  final blob = globalContext.getProperty<JSFunction>('Blob'.toJS).callAsConstructor<JSObject>(
      <JSAny>[bytes.toJS].toJS);
  final bitmap = await globalContext
      .callMethod<JSPromise<JSObject>>('createImageBitmap'.toJS, blob)
      .toDart;
  final srcW = bitmap.getProperty<JSNumber>('width'.toJS).toDartInt;
  final srcH = bitmap.getProperty<JSNumber>('height'.toJS).toDartInt;
  final scale = math.min(1.0, maxSide / math.max(srcW, srcH));
  final w = math.max(1, (srcW * scale).round());
  final h = math.max(1, (srcH * scale).round());

  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final canvas = doc.callMethod<JSObject>('createElement'.toJS, 'canvas'.toJS);
  canvas.setProperty('width'.toJS, w.toJS);
  canvas.setProperty('height'.toJS, h.toJS);
  final ctx = canvas.callMethod<JSObject>('getContext'.toJS, '2d'.toJS);
  ctx.callMethodVarArgs<JSAny?>('drawImage'.toJS,
      <JSAny?>[bitmap, 0.toJS, 0.toJS, w.toJS, h.toJS]);
  bitmap.callMethod<JSAny?>('close'.toJS);
  final imageData = ctx.callMethodVarArgs<JSObject>('getImageData'.toJS,
      <JSAny?>[0.toJS, 0.toJS, w.toJS, h.toJS]);
  final data = imageData.getProperty<JSUint8ClampedArray>('data'.toJS).toDart;
  final pixels = Uint8List.view(data.buffer, data.offsetInBytes, data.lengthInBytes);

  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888, completer.complete);
  return _SingleFrameCodec(await completer.future);
}

class _SingleFrameCodec implements ui.Codec {
  _SingleFrameCodec(this._image);
  final ui.Image _image;

  @override
  int get frameCount => 1;
  @override
  int get repetitionCount => 0;
  @override
  Future<ui.FrameInfo> getNextFrame() async => _Frame(_image.clone());
  @override
  void dispose() => _image.dispose();
}

class _Frame implements ui.FrameInfo {
  _Frame(this.image);
  @override
  final ui.Image image;
  @override
  Duration get duration => Duration.zero;
}
