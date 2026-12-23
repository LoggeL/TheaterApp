import 'dart:math';

import '../../../core/ids.dart';

/// A new id (UUID, version 4) for a line, role, note or batch: given on this
/// device, so that one can write without a connection.
String newScriptId() {
  final hex = randomHex();
  final variant = (int.parse(hex[16], radix: 16) & 3 | 8).toRadixString(16);
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '4${hex.substring(13, 16)}-$variant${hex.substring(17, 20)}-'
      '${hex.substring(20)}';
}

const _letters = 'BCDFGHJKMNPQRSTVWXZ';

/// A new id for a scene, like `K7M4X`. Apps up to 0.18.1 show it in place of
/// the number, so it is short, and without vowels it makes no words. Drawn
/// again while it is [taken].
String newSceneId(bool Function(String id) taken) {
  final random = Random.secure();
  String one(String from) => from[random.nextInt(from.length)];
  while (true) {
    final id = [
      one(_letters),
      for (var i = 0; i < 4; i++) one('${_letters}23456789'),
    ].join();
    if (!taken(id)) return id;
  }
}
