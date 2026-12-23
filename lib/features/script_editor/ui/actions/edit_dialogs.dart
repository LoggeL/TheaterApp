import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../desk/writing_desk.dart';
import 'written_guard.dart';

export 'role_dialog.dart' show editRole;

/// A small dialog with [fields]; [save] runs when it is confirmed.
Future<void> _ask(
  BuildContext context, {
  required String title,
  required List<
    ({TextEditingController text, String label, String? hint, bool wide})
  >
  fields,
  required VoidCallback save,
  String confirm = 'Übernehmen',
}) async {
  final done = await showDialog<bool>(
    context: context,
    builder: (context) => WrittenGuard(
      fields: [for (final field in fields) field.text],
      child: AlertDialog(
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, field) in fields.indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? StageSpace.s : 12),
                  child: TextField(
                    controller: field.text,
                    autofocus: i == 0,
                    minLines: field.wide ? 2 : 1,
                    maxLines: field.wide ? 5 : 1,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: field.label,
                      hintText: field.hint,
                    ),
                    onSubmitted: field.wide
                        ? null
                        : (_) => Navigator.pop(context, true),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
  if (done == true) save();
  // The dialog still shows them while it fades out.
  Future.delayed(const Duration(seconds: 1), () {
    for (final field in fields) {
      field.text.dispose();
    }
  });
}

TextEditingController _filled(String text) =>
    TextEditingController(text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);

Future<void> editScene(
  BuildContext context,
  WritingDesk desk,
  SourceScene scene,
) {
  final title = _filled(scene.title), number = _filled(scene.number);
  return _ask(
    context,
    title: scene.parked ? 'Szene umbenennen' : 'Titel und Nummer',
    fields: [
      (text: title, label: 'Titel', hint: null, wide: false),
      if (!scene.parked)
        (text: number, label: 'Nummer', hint: 'z. B. 3 oder 10.5', wide: false),
    ],
    save: () => desk.editor.together(() {
      void write(String field, TextEditingController text, String from) =>
          desk.editor.writeText(
            EntryType.scene,
            scene.id,
            field,
            text.text.trim(),
            from: from,
          );
      write('title', title, scene.title);
      if (!scene.parked) write('number', number, scene.number);
    }),
  );
}

Future<void> editMicrophone(
  BuildContext context,
  WritingDesk desk,
  SourceBlock block,
) {
  final text = _filled(block.microphone);
  return _ask(
    context,
    title: 'Mikrofon dieser Zeile',
    fields: [(text: text, label: 'Kanal', hint: 'z. B. 3', wide: false)],
    save: () => desk.editor.writeText(
      EntryType.block,
      block.id,
      'microphone',
      text.text.trim(),
      from: block.microphone,
    ),
  );
}

Future<void> addRole(BuildContext context, WritingDesk desk) {
  final name = TextEditingController();
  return _ask(
    context,
    title: 'Neue Rolle',
    confirm: 'Anlegen',
    fields: [(text: name, label: 'Name im Drehbuch', hint: null, wide: false)],
    save: () {
      if (name.text.trim().isNotEmpty) desk.editor.roleNamed(name.text.trim());
    },
  );
}

/// A note in the margin of a line or scene.
Future<void> addNote(
  BuildContext context,
  WritingDesk desk, {
  required NoteTarget on,
  required String target,
  required String title,
}) {
  final text = TextEditingController();
  return _ask(
    context,
    title: title,
    confirm: 'Anheften',
    fields: [
      (
        text: text,
        label: 'Randnotiz',
        hint: 'Sehen nur alle, die mitschreiben',
        wide: true,
      ),
    ],
    save: () {
      final note = text.text.trim();
      if (note.isNotEmpty) {
        desk.editor.addNote(on: on, target: target, text: note);
      }
    },
  );
}

/// Chooses who speaks [ids]: one role, or several together.
Future<void> pickSpeakers(
  BuildContext context,
  WritingDesk desk,
  List<String> ids,
) async {
  final roles = await showDialog<List<String>>(
    context: context,
    builder: (_) => _SpeakerDialog(desk: desk, ids: ids),
  );
  if (roles != null) desk.speakLines(ids, roles);
}

class _SpeakerDialog extends StatefulWidget {
  const _SpeakerDialog({required this.desk, required this.ids});
  final WritingDesk desk;
  final List<String> ids;

  @override
  State<_SpeakerDialog> createState() => _SpeakerDialogState();
}

class _SpeakerDialogState extends State<_SpeakerDialog> {
  final _search = TextEditingController();
  late final Set<String> _picked, _before;

  @override
  void initState() {
    super.initState();
    final sets = [
      for (final id in widget.ids) (widget.desk.block(id)?.roles ?? const []),
    ];
    // Different speakers so far: nobody is marked.
    _picked = sets.every((s) => s.join() == sets.first.join())
        ? {...sets.first}
        : {};
    _before = {..._picked};
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _done([String? only]) =>
      Navigator.pop(context, only == null ? _picked.toList() : [only]);

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim(), wanted = query.toLowerCase();
    final roles = [
      for (final role in widget.desk.roles)
        if (role.name.toLowerCase().contains(wanted)) role,
    ];
    final exact = roles.any((r) => r.name.toLowerCase() == wanted);
    return DiscardGuard(
      dirty: !setEquals(_picked, _before),
      child: AlertDialog(
        title: Text(
          widget.ids.length == 1
              ? 'Wer spricht?'
              : 'Wer spricht diese ${widget.ids.length} Zeilen?',
        ),
        contentPadding: const EdgeInsets.fromLTRB(0, StageSpace.l, 0, 0),
        content: SizedBox(
          width: 380,
          height: 420,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.xl),
                child: TextField(
                  controller: _search,
                  autofocus: !widget.desk.touchKeyboard,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    hintText: 'Rolle suchen oder neu anlegen',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (roles.isNotEmpty && query.isNotEmpty) {
                      _done(roles.first.id);
                    } else if (query.isNotEmpty) {
                      _done(widget.desk.editor.roleNamed(query));
                    } else {
                      _done();
                    }
                  },
                ),
              ),
              const SizedBox(height: StageSpace.s),
              Expanded(
                child: ListView(
                  children: [
                    for (final role in roles)
                      CheckboxListTile(
                        value: _picked.contains(role.id),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: StageSpace.l,
                        ),
                        title: Text(role.name, style: StageText.row),
                        subtitle: role.actor.isEmpty ? null : Text(role.actor),
                        onChanged: (on) => setState(() {
                          on! ? _picked.add(role.id) : _picked.remove(role.id);
                        }),
                      ),
                    if (query.isNotEmpty && !exact)
                      ListTile(
                        leading: const Icon(Icons.person_add_alt_1_outlined),
                        title: Text('„$query“ anlegen', style: StageText.row),
                        onTap: () => _done(widget.desk.editor.roleNamed(query)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(onPressed: _done, child: const Text('Übernehmen')),
        ],
      ),
    );
  }
}
