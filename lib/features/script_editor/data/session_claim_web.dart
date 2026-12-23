import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Holds [name] until the result is called or the tab is gone; null when it
/// is held already, by this tab or another one.
Future<void Function()?> claimSession(String name) async {
  // Older browsers do not have them, nor does a page without HTTPS.
  if (!web.window.navigator.has('locks')) return claimBySign(name);
  try {
    return await _lock(name);
  } catch (_) {
    return claimBySign(name);
  }
}

Future<void Function()?> _lock(String name) {
  final answer = Completer<void Function()?>(), held = Completer<JSAny?>();
  JSPromise<JSAny?> granted(web.Lock? lock) {
    if (lock == null) {
      answer.complete(null);
      held.complete(null);
    } else {
      answer.complete(() {
        if (!held.isCompleted) held.complete(null);
      });
    }
    return held.future.toJS;
  }

  web.window.navigator.locks
      .request(
        'theater-script/$name',
        web.LockOptions(ifAvailable: true),
        granted.toJS,
      )
      .toDart
      .then(
        (_) {},
        onError: (Object error) {
          if (!answer.isCompleted) answer.completeError(error);
        },
      );
  return answer.future;
}

/// How often a session without a lock shows that it is alive. A tab in the
/// background may only do so once a minute.
const _beat = Duration(seconds: 10), _silence = Duration(minutes: 3);
const _prefix = 'theater-script-alive/';
final _held = <String>{};

/// The same without locks: a time in the storage that is written again and
/// again. A tab that sleeps for long may be taken for dead. What it has not
/// sent then goes out twice, which the server and the editor put up with.
@visibleForTesting
Future<void Function()?> claimBySign(String name, {DateTime? now}) async {
  final storage = web.window.localStorage, key = '$_prefix$name';
  int time() => DateTime.now().millisecondsSinceEpoch;
  final seen = int.tryParse(storage.getItem(key) ?? '') ?? 0;
  final since = (now?.millisecondsSinceEpoch ?? time()) - seen;
  if (_held.contains(name) || since.abs() < _silence.inMilliseconds) {
    return null;
  }
  void show() {
    try {
      storage.setItem(key, '${time()}');
    } catch (_) {
      // A full storage: then another tab may take over too early.
    }
  }

  _held.add(name);
  show();
  final timer = Timer.periodic(_beat, (_) => show());
  // Reloaded or closed, the next page may take over at once.
  final hide = ((web.Event _) => storage.removeItem(key)).toJS;
  final back = ((web.Event _) => show()).toJS;
  web.window
    ..addEventListener('pagehide', hide)
    ..addEventListener('pageshow', back);
  return () {
    if (!_held.remove(name)) return;
    timer.cancel();
    web.window
      ..removeEventListener('pagehide', hide)
      ..removeEventListener('pageshow', back);
    storage.removeItem(key);
  };
}
