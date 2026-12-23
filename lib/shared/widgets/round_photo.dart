/// A photo cut to a circle while it is decoded, see [roundPhoto].
library;

export 'round_photo_io.dart'
    if (dart.library.js_interop) 'round_photo_web.dart';
