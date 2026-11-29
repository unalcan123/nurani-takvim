/// TV (Tizen) image decoding without a GPU. See [tvDecodeImage].
library;

export 'tv_image_codec_stub.dart' if (dart.library.js_interop) 'tv_image_codec_web.dart';
