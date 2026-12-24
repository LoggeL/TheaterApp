import 'dart:math';

import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'person_label.dart';
import 'person_picker.dart';
import 'wish_board.dart';

/// Lets the author say which characters they imagine [person] in: the other
/// way round of [pickWishes], and like there every tap is written at once.
///
/// Whoever is added comes after those who are there already. Characters that
/// are cast in the app are not offered.
Future<void> pickParts(
  BuildContext context, {
  required StoryDesk story,
  required WishPerson person,
}) {
  final size = MediaQuery.sizeOf(context);
  final picker = _PartPicker(story: story, person: person);
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .92,
        child: picker,
      ),
    );
  }
  final surface = Theme.of(context).colorScheme.surface;
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: surface,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 560,
        height: min(size.height * .85, 800),
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.xl),
          child: picker,
        ),
      ),
    ),
  );
}

class _PartPicker extends StatefulWidget {
  const _PartPicker({required this.story, required this.person});
  final StoryDesk story;
  final WishPerson person;

  @override
  State<_PartPicker> createState() => _PartPickerState();
}

class _PartPickerState extends State<_PartPicker> {
  /// The characters nobody had when it was opened. They stay on top, so that
  /// no row runs away from under the finger.
  Set<String>? _open;

  /// The free names that had to make way, to come back with a second tap.
  final _before = <String, String>{};

  WishPerson get _person => widget.person;

  /// Whether the person is wished for, in the first place or not.
  bool _has(FigureCast cast) => switch (_person.player.personId) {
    final id? => cast.wishes.any((m) => m.id == id),
    null =>
      cast.figure.guest.trim().isNotEmpty &&
          WishBoard.guestOf(cast.figure).key == _person.player.key,
  };

  void _toggle(FigureCast cast) {
    final editor = widget.story.editor, figure = cast.figure;
    final has = _has(cast);
    if (_person.player.personId case final id?) {
      final there = {for (final m in cast.wishes) '${m.id}'};
      return editor.wishFor(figure.ref, [
        for (final other in figure.people)
          if (there.contains(other) && other != '$id') other,
        if (!has) '$id',
        // Whoever is gone may come back.
        for (final other in figure.people)
          if (!there.contains(other)) other,
      ]);
    }
    if (!has) _before[figure.ref] = figure.guest;
    editor.writeFigure(figure.ref, {
      'guest': has ? _before.remove(figure.ref) ?? '' : _person.name,
    });
  }

  @override
  Widget build(BuildContext context) => StoryBuilder(
    editor: widget.story.editor,
    builder: (context, book) => WishCastBuilder(
      story: widget.story,
      book: book,
      builder: (context, all) => Column(
        children: [
          Expanded(child: _page(context, all)),
          BottomActionBar(
            action: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fertig'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _page(BuildContext context, WishCast all) {
    final scheme = Theme.of(context).colorScheme;
    final inset = EdgeInsets.symmetric(horizontal: StageSpace.page(context));
    final id = _person.player.personId;
    final gone = id != null && all.members.every((m) => m.id != id);
    final casts = [
      for (final cast in all.casts)
        if (!gone && !cast.isCast) cast,
    ];
    final settled = [
      for (final cast in all.casts)
        if (!gone && cast.isCast && cast.member?.id == id)
          figureName(cast.figure),
    ];
    final open = _open ??= {
      for (final cast in casts)
        if (cast.isOpen) cast.figure.ref,
    };
    final first = <FigureCast>[], then = <FigureCast>[];
    for (final cast in casts) {
      (open.contains(cast.figure.ref) ? first : then).add(cast);
    }
    Widget rows(List<FigureCast> casts) => SliverRowSheet.builder(
      leading: false,
      padding: inset,
      itemCount: casts.length,
      itemBuilder: (context, i) => _row(context, all, casts[i]),
    );
    Widget text(Widget child) => SliverPadding(
      padding: inset,
      sliver: SliverToBoxAdapter(child: child),
    );
    return CustomScrollView(
      slivers: [
        text(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: WholeText(
                  'Wen könnte ${_person.name} spielen?',
                  style: StageText.spotlight.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(height: StageSpace.xs),
              WholeText(
                [
                  'Das steht nur in der Story, niemand wird benachrichtigt.',
                  if (settled.isNotEmpty)
                    'In der App besetzt als ${listed(settled)}.',
                ].join(' '),
                style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (casts.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.l),
                  child: EmptyRow(
                    gone
                        ? 'Diese Person ist nicht mehr dabei.'
                        : 'Alle Figuren sind in der App schon besetzt.',
                  ),
                ),
            ],
          ),
        ),
        if (first.isNotEmpty) ...[
          text(const SectionHead('Noch offen', top: StageSpace.l)),
          rows(first),
        ],
        if (then.isNotEmpty) ...[
          text(
            SectionHead(
              first.isEmpty ? 'Figuren' : 'Schon mit jemandem',
              top: StageSpace.l,
            ),
          ),
          rows(then),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xl)),
      ],
    );
  }

  Widget _row(BuildContext context, WishCast all, FigureCast cast) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final has = _has(cast), id = _person.player.personId;
    final first = cast.player?.key == _person.player.key;
    final hint = id == null ? null : wishHint(all, cast.figure, id);
    final clash = hint != null && hint.clash
        ? hint.text.split('\n').first
        : null;
    final weight = cast.figure.weight.isEmpty
        ? null
        : choicesOf('weight', CardKind.figure)[cast.figure.weight];
    final now = [
      ?weight,
      cast.isOpen
          ? 'Offen'
          : first
          ? castOriginLabel(cast.origin)
          : has
          ? 'Ersatz nach ${cast.name}'
          : '${castOriginLabel(cast.origin)}: ${cast.name}',
    ].join(' · ');
    return SheetRow(
      key: ValueKey(cast.figure.ref),
      title: figureName(cast.figure),
      subtitle: [now, ?clash].join('\n'),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            now,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (clash != null)
            Text(
              clash,
              style: StageText.note.copyWith(
                color: StageTheme.amberTone.of(theme.brightness),
              ),
            ),
        ],
      ),
      trailing: Icon(
        has ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: has ? scheme.primary : scheme.outline,
      ),
      checked: has,
      onTap: () => _toggle(cast),
    );
  }
}
