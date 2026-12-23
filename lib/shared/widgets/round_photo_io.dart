import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// Null: only the browser has to cut photos before drawing them.
ImageProvider? roundPhoto(
  Uint8List bytes, {
  required int size,
  Alignment alignment = Alignment.center,
}) => null;
