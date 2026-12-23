final _claimed = <String>{};

/// Holds [name] until the result is called; null when it is held already.
Future<void Function()?> claimSession(String name) async =>
    _claimed.add(name) ? () => _claimed.remove(name) : null;
