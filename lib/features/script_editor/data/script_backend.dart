import '../../../core/json.dart';

/// The server and the storage of one account, for the script editor. It stays
/// with that account: once somebody else signs in, nothing goes out any more.
abstract interface class ScriptBackend {
  /// Whether the account is still the one signed in.
  bool get active;

  /// Throws an `ApiException` when it is not [active].
  Future<JsonMap> request(String path, {String method, JsonMap? body});

  /// The account's storage. What is [unsent] is kept apart: signing out
  /// deletes the copies of what the server has, never what it does not have.
  Future<JsonMap?> read(String key, {bool unsent});
  Future<void> write(String key, JsonMap value, {bool unsent});
  Future<void> remove(String key, {bool unsent});

  /// The names of all that is unsent, other tabs' included.
  Future<List<String>> unsentKeys();

  /// Makes the unsent [key] this session's own, for as long as it lives or
  /// until it calls the result. Null when another living one has it, in this
  /// tab or in another.
  Future<void Function()?> claim(String key);
}

/// What a session of the editor keeps as unsent: what is to be sent or
/// decided, and once the script was deleted at the server what had been
/// written into it. Each session has its own, so that two tabs do not get in
/// each other's way; what one leaves behind the next takes over.
enum UnsentKind {
  open('script_open:'),
  lost('script_lost:');

  const UnsentKind(this._name);
  final String _name;

  String key(String productionId, String session) =>
      '$_name$productionId/$session';

  /// The play [key] belongs to; null when it is of another kind.
  String? playOf(String key) {
    final end = key.lastIndexOf('/');
    return key.startsWith(_name) && end > _name.length
        ? key.substring(_name.length, end)
        : null;
  }
}

/// Where the script of a play is kept on this device, and what others wrote in
/// it since.
String scriptCopyKey(String productionId) => 'script_source:$productionId';
String scriptLogKey(String productionId) => 'script_log:$productionId';

/// The play the copy [key] is of; null when it is something else.
String? scriptCopyOf(String key) => switch (key.split(':')) {
  ['script_source' || 'script_log', final id, ...final rest] => [
    id,
    ...rest,
  ].join(':'),
  _ => null,
};

/// Text from a script that was deleted before the text got to the server.
typedef LostScript = ({String productionId, String title, String text});

/// What was written into scripts on this device and is not at the server.
class UnsentScripts {
  const UnsentScripts([this._records = const {}]);

  /// By key; of an open one only whether something is to be sent.
  final Map<String, JsonMap> _records;

  /// With [value] stored as [key], or without it.
  UnsentScripts having(String key, JsonMap? value) {
    final open = UnsentKind.open.playOf(key) != null;
    if (!open && UnsentKind.lost.playOf(key) == null) return this;
    final record = value == null
        ? null
        : open
        ? {'waiting': _isSome(value['sending']) || _isSome(value['pending'])}
        : {'title': value['title'], 'text': value['text']};
    final known = _records[key];
    if (record == null ? known == null : _isSame(record, known)) return this;
    final next = {..._records}..remove(key);
    if (record != null) next[key] = record;
    return UnsentScripts(next);
  }

  static bool _isSome(Object? value) => value is List && value.isNotEmpty;
  static bool _isSame(JsonMap a, JsonMap? b) =>
      b != null && a.entries.every((e) => b[e.key] == e.value);

  Set<String> _open({required bool waiting}) => {
    for (final MapEntry(:key, :value) in _records.entries)
      if (value['waiting'] == waiting) ?UnsentKind.open.playOf(key),
  };

  /// The plays with something to send.
  Set<String> get waiting => _open(waiting: true);

  /// The plays where only texts are left that somebody has to decide about.
  Set<String> get undecided =>
      _open(waiting: false).difference(_open(waiting: true));

  /// By the id of the play.
  Map<String, LostScript> get lost {
    final found = <String, LostScript>{};
    for (final MapEntry(:key, :value) in _records.entries) {
      final id = UnsentKind.lost.playOf(key);
      if (id == null) continue;
      final before = found[id], title = textValue(value['title']);
      found[id] = (
        productionId: id,
        title: before == null || before.title.isEmpty ? title : before.title,
        text: [?before?.text, textValue(value['text'])].join('\n\n'),
      );
    }
    return found;
  }

  /// The keys of what is lost from the play [id].
  List<String> lostKeys(String id) => [
    for (final key in _records.keys)
      if (UnsentKind.lost.playOf(key) == id) key,
  ];
}
