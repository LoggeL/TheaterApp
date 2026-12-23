import 'script_document.dart';

final _numbered = RegExp(r'^([1-9]\d*)\w?$');
final _leading = RegExp(r'^\d+(?:\.\d+)?');

/// The number people call a scene by: as the server names it in [numbers]
/// (`Production.sceneNumbers`), else as the script does. Scripts of the old
/// service carry it as the scene's id. Null for a scene without one, and for
/// any other id as long as neither is known on this device.
String? sceneNumber(
  ScriptDocument? document,
  String sceneId, {
  Map<String, String>? numbers,
}) {
  if (numbers?[sceneId] case final number?) {
    return number.isEmpty ? null : number;
  }
  final scene = document?.scenes.where((s) => s.id == sceneId).firstOrNull;
  if (scene?.number case final number?) return number;
  if (_numbered.hasMatch(sceneId)) return sceneId;
  return scene == null ? null : '${scene.ordinal + 1}';
}

Map<String, int> _places(ScriptDocument? document) => {
  for (final (i, scene) in (document?.scenes ?? const []).indexed) scene.id: i,
};

/// [sceneIds] in the order of the play, without the script that of their
/// numbers; planning keeps them as they were ticked.
List<String> scenesInOrder(
  ScriptDocument? document,
  Iterable<String> sceneIds, {
  Map<String, String>? numbers,
}) {
  final places = _places(document);
  (double, String) byNumber(String id) {
    final number = sceneNumber(null, id, numbers: numbers) ?? '';
    return (
      double.tryParse(_leading.stringMatch(number) ?? '') ?? 0,
      number.isEmpty ? id : number,
    );
  }

  return sceneIds.toSet().toList()..sort((a, b) {
    final x = places[a], y = places[b];
    if (x != null && y != null) return x.compareTo(y);
    final (m, left) = byNumber(a);
    final (n, right) = byNumber(b);
    return m != n ? m.compareTo(n) : left.compareTo(right);
  });
}

/// Which scenes [sceneIds] are: 'Szene 3', 'Szenen 1, 3, 4' or, three and
/// more in a row in short, 'Szenen 1–4, 7'. Without their numbers only how
/// many. Null without any.
String? scenesLabel(
  ScriptDocument? document,
  Iterable<String> sceneIds, {
  Map<String, String>? numbers,
}) {
  final ids = scenesInOrder(document, sceneIds, numbers: numbers);
  if (ids.isEmpty) return null;
  final names = [
    for (final id in ids) ?sceneNumber(document, id, numbers: numbers),
  ];
  if (names.length < ids.length) {
    return ids.length == 1 ? '1 Szene' : '${ids.length} Szenen';
  }
  if (names.length == 1) return 'Szene ${names.single}';
  final places = _places(document);
  // Without the script only whole numbers tell that nothing lies between.
  bool follows(int i) {
    final before = places[ids[i - 1]], place = places[ids[i]];
    if (before != null && place != null) return place == before + 1;
    final number = int.tryParse(names[i]);
    return number != null && int.tryParse(names[i - 1]) == number - 1;
  }

  final parts = <String>[];
  for (var start = 0; start < ids.length;) {
    var end = start;
    while (end + 1 < ids.length && follows(end + 1)) {
      end++;
    }
    if (end - start >= 2) {
      parts.add('${names[start]}–${names[end]}');
      start = end + 1;
    } else {
      parts.add(names[start++]);
    }
  }
  return 'Szenen ${parts.join(', ')}';
}
