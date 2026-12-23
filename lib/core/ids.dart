import 'dart:math';

/// [bytes] random bytes as lower-case hex, e.g. for idempotency keys.
/// Cryptographically random unless the platform offers no such source or
/// [random] replaces it (tests).
String randomHex([int bytes = 16, Random? random]) {
  final source = random ?? _secure();
  final buffer = StringBuffer();
  for (var i = 0; i < bytes; i++) {
    buffer.write(source.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

Random _secure() {
  try {
    return Random.secure();
  } on UnsupportedError {
    return Random();
  }
}
