import 'script_document.dart';

final _numbered = RegExp(r'^([1-9]\d*)\w?$');

/// The number people call a scene by. Imported scripts carry it as the
/// scene's id. Null for any other id as long as [document] is not on this
/// device.
String? sceneNumber(ScriptDocument? document, String sceneId) {
  if (_numbered.hasMatch(sceneId)) return sceneId;
  final scene = document?.scenes.where((s) => s.id == sceneId).firstOrNull;
  return scene == null ? null : '${scene.ordinal + 1}';
}

Map<String, int> _places(ScriptDocument? document) => {
  for (final (i, scene) in (document?.scenes ?? const []).indexed) scene.id: i,
};

/// [sceneIds] in the order of the play; planning keeps them as they were
/// ticked.
List<String> scenesInOrder(
  ScriptDocument? document,
  Iterable<String> sceneIds,
) {
  final places = _places(document);
  int number(String id) =>
      int.tryParse(_numbered.firstMatch(id)?.group(1) ?? '') ?? 0;
  return sceneIds.toSet().toList()..sort((a, b) {
    final x = places[a], y = places[b];
    if (x != null && y != null) return x.compareTo(y);
    final byNumber = number(a).compareTo(number(b));
    return byNumber != 0 ? byNumber : a.compareTo(b);
  });
}

/// Which scenes [sceneIds] are: 'Szene 3', 'Szenen 1, 3, 4' or, three and
/// more in a row in short, 'Szenen 1–4, 7'. Without their numbers only how
/// many. Null without any.
String? scenesLabel(ScriptDocument? document, Iterable<String> sceneIds) {
  final ids = scenesInOrder(document, sceneIds);
  if (ids.isEmpty) return null;
  final numbers = [for (final id in ids) ?sceneNumber(document, id)];
  if (numbers.length < ids.length) {
    return ids.length == 1 ? '1 Szene' : '${ids.length} Szenen';
  }
  if (numbers.length == 1) return 'Szene ${numbers.single}';
  final places = _places(document);
  // Without the script only whole numbers tell that nothing lies between.
  bool follows(int i) {
    final before = places[ids[i - 1]], place = places[ids[i]];
    if (before != null && place != null) return place == before + 1;
    final number = int.tryParse(numbers[i]);
    return number != null && int.tryParse(numbers[i - 1]) == number - 1;
  }

  final parts = <String>[];
  for (var start = 0; start < ids.length;) {
    var end = start;
    while (end + 1 < ids.length && follows(end + 1)) {
      end++;
    }
    if (end - start >= 2) {
      parts.add('${numbers[start]}–${numbers[end]}');
      start = end + 1;
    } else {
      parts.add(numbers[start++]);
    }
  }
  return 'Szenen ${parts.join(', ')}';
}
