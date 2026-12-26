import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../domain/script_checks.dart' show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../desk/line_text.dart' show textChange;
import 'plain_line.dart';

/// How much [diff] is, in a few words: „3 neu, 2 geändert“.
List<String> diffSummary(ScriptDiff diff) => [
  if (diff.added.isNotEmpty)
    Fmt.count(diff.added.length, 'neue Zeile', 'neue Zeilen'),
  if (diff.changed.isNotEmpty) '${diff.changed.length} geändert',
  if (diff.removed.isNotEmpty) '${diff.removed.length} gestrichen',
  if (diff.moved.isNotEmpty) '${diff.moved.length} verschoben',
  if (diff.scenes.isNotEmpty)
    Fmt.count(diff.scenes.length, 'Szene geändert', 'Szenen geändert'),
  if (diff.roles.isNotEmpty)
    Fmt.count(diff.roles.length, 'Rolle geändert', 'Rollen geändert'),
];

/// All of [diff] in playing order, scene by scene: what is new, what became
/// of a line and what is gone. A sliver, since it may be a whole play.
class DiffList extends StatelessWidget {
  const DiffList({
    super.key,
    required this.diff,
    required this.before,
    required this.after,
    this.begins = const {},
    this.onOpenBlock,
  });
  final ScriptDiff diff;
  final ScriptSource before, after;

  /// The first words of scenes without a title, by their id.
  final Map<String, String> begins;

  /// Leads to a line that is still there.
  final ValueChanged<String>? onOpenBlock;

  List<Widget Function(BuildContext context)> _rows() {
    final names = {
      for (final role in before.roles) role.id: role.name,
      for (final role in after.roles) role.id: role.name,
    };
    String speakers(SourceBlock block) =>
        block.roles.map((id) => names[id] ?? id).join(', ');
    final scenes = {
      for (final s in before.scenes) s.id: s,
      for (final s in after.scenes) s.id: s,
    };
    final places = {
      for (final (i, b) in before.blocks.indexed) b.id: i,
      for (final (i, b) in after.blocks.indexed) b.id: i,
    };
    final byScene = <String, List<(int, Widget)>>{};
    void add(SourceBlock block, Widget row) =>
        (byScene[block.sceneId] ??= []).add((places[block.id] ?? 0, row));
    for (final block in diff.added) {
      add(
        block,
        _Entry(
          label: 'Neu',
          tone: _Tone.added,
          onTap: onOpenBlock == null ? null : () => onOpenBlock!(block.id),
          child: PlainLine(
            kind: block.kind,
            speakers: speakers(block),
            text: block.text,
          ),
        ),
      );
    }
    for (final (before: old, after: now) in diff.changed) {
      add(
        now,
        _Entry(
          label: 'Geändert',
          onTap: onOpenBlock == null ? null : () => onOpenBlock!(now.id),
          child: _Changed(
            before: old,
            after: now,
            oldSpeakers: speakers(old),
            speakers: speakers(now),
          ),
        ),
      );
    }
    for (final block in diff.removed) {
      add(
        block,
        _Entry(
          label: 'Gestrichen',
          tone: _Tone.removed,
          child: PlainLine(
            kind: block.kind,
            speakers: speakers(block),
            text: block.text,
            struck: true,
          ),
        ),
      );
    }
    for (final block in diff.moved) {
      add(
        block,
        _Entry(
          label: 'Verschoben',
          onTap: onOpenBlock == null ? null : () => onOpenBlock!(block.id),
          child: PlainLine(
            kind: block.kind,
            speakers: speakers(block),
            text: block.text,
          ),
        ),
      );
    }
    final headings = {
      for (final change in diff.scenes)
        (change.after ?? change.before)!.id: change,
    };
    final order = [
      for (final s in after.scenes) s.id,
      for (final s in before.scenes)
        if (!after.scenes.any((now) => now.id == s.id)) s.id,
    ];
    String title(SourceScene scene) => [
      sceneName(scene),
      if (scene.title.isNotEmpty && scene.number.isNotEmpty) scene.title,
      if (scene.title.isEmpty) ?begins[scene.id],
    ].join(' · ');
    return [
      if (diff.roles.isNotEmpty) ...[
        (_) => const _Head('Rollen'),
        for (final (before: old, after: now) in diff.roles)
          (_) => _Entry(
            label: old == null
                ? 'Neu'
                : now == null
                ? 'Gestrichen'
                : 'Geändert',
            tone: old == null
                ? _Tone.added
                : now == null
                ? _Tone.removed
                : _Tone.changed,
            child: Text(switch ((old, now)) {
              (null, final now?) => _role(now),
              (final old?, null) => _role(old),
              (final old?, final now?) =>
                '${_role(now)} (vorher ${_role(old)})',
              _ => '',
            }, style: StageText.note),
          ),
      ],
      for (final id in order)
        if (headings.containsKey(id) || byScene.containsKey(id)) ...[
          (_) => _Head(
            scenes[id] == null ? 'Szene' : title(scenes[id]!),
            note: switch (headings[id]) {
              null => null,
              (before: null, after: _) => 'Neue Szene',
              (before: _, after: null) => 'Szene gestrichen',
              (before: final old, after: _) => 'Vorher: ${title(old!)}',
            },
          ),
          for (final (_, row) in [
            ...?byScene[id],
          ]..sort((a, b) => a.$1.compareTo(b.$1)))
            (_) => row,
        ],
    ];
  }

  static String _role(SourceRole role) => [
    role.name,
    if (role.actor.isNotEmpty) role.actor,
    if (role.microphone.isNotEmpty) 'Mikro ${role.microphone}',
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => rows[i](context),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.title, {this.note});
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: StageSpace.l, bottom: StageSpace.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: StageText.section.copyWith(fontSize: 15)),
        ),
        if (note != null)
          Text(
            note!,
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    ),
  );
}

enum _Tone { added, changed, removed }

class _Entry extends StatelessWidget {
  const _Entry({
    required this.label,
    this.tone = _Tone.changed,
    this.onTap,
    required this.child,
  });
  final String label;
  final _Tone tone;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final edge = switch (tone) {
      _Tone.added => addedTone(theme.brightness).foreground,
      _Tone.removed => removedTone(theme.brightness).foreground,
      _Tone.changed => theme.colorScheme.outline,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: BorderDirectional(start: BorderSide(color: edge, width: 3)),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: StageText.small.copyWith(
                    color: tone == _Tone.changed
                        ? theme.colorScheme.onSurfaceVariant
                        : edge,
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line then and now, with the words that differ marked.
class _Changed extends StatelessWidget {
  const _Changed({
    required this.before,
    required this.after,
    required this.oldSpeakers,
    required this.speakers,
  });
  final SourceBlock before, after;
  final String oldSpeakers, speakers;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    if (before.text == after.text) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlainLine(
            kind: before.kind,
            speakers: oldSpeakers,
            text: before.text,
            struck: true,
            maxLines: 1,
          ),
          PlainLine(kind: after.kind, speakers: speakers, text: after.text),
          if (before.microphone != after.microphone)
            Text(
              'Mikrofon ${after.microphone.isEmpty ? 'keins' : after.microphone}'
              ' (vorher ${before.microphone.isEmpty ? 'keins' : before.microphone})',
              style: StageText.note,
            ),
        ],
      );
    }
    final change = textChange(before.text, after.text);
    var start = change.start, oldEnd = change.oldEnd;
    var end = change.start + change.inserted.length;
    // Whole words are easier to compare than letters.
    final tail = before.text.length - oldEnd;
    bool inWord(String text, int at) =>
        at > 0 && at < text.length && text[at - 1] != ' ' && text[at] != ' ';
    while (start > 0 &&
        (inWord(before.text, start) || inWord(after.text, start))) {
      start--;
    }
    var kept = tail;
    while (kept > 0 &&
        (inWord(before.text, before.text.length - kept) ||
            inWord(after.text, after.text.length - kept))) {
      kept--;
    }
    oldEnd = before.text.length - kept;
    end = after.text.length - kept;
    List<TextSpan> marked(
      String text,
      int from,
      int to,
      ({Color fill, Color foreground}) tone, {
      bool struck = false,
    }) => [
      TextSpan(text: text.substring(0, from)),
      if (to > from)
        TextSpan(
          text: text.substring(from, to),
          style: TextStyle(
            color: tone.foreground,
            backgroundColor: tone.fill,
            decoration: struck ? TextDecoration.lineThrough : null,
          ),
        ),
      TextSpan(text: text.substring(to)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlainLine(
          kind: before.kind,
          speakers: oldSpeakers,
          text: before.text,
          spans: marked(
            before.text,
            start,
            oldEnd < start ? start : oldEnd,
            removedTone(brightness),
            struck: true,
          ),
        ),
        const SizedBox(height: 2),
        PlainLine(
          kind: after.kind,
          speakers: speakers,
          text: after.text,
          spans: marked(
            after.text,
            start,
            end < start ? start : end,
            addedTone(brightness),
          ),
        ),
      ],
    );
  }
}
