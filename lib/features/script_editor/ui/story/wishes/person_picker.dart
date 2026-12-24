import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../../app/theme/stage_theme.dart';
import '../../../../../core/models.dart';
import '../../../../../shared/layout/breakpoints.dart';
import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../domain/script_source.dart' show SourceScene;
import '../../../domain/story/story_edits.dart';
import '../../planning/planning_parts.dart';
import '../../undo_message.dart';
import '../kit/story_builder.dart';
import '../story_desk.dart';
import 'person_label.dart';

/// Lets the author say whom they imagine as the character [figure] leads to:
/// members in the order they are wished for, somebody outside the app, or
/// nobody. A sheet on phones, a dialog on wider windows.
///
/// Every tap is written to the story at once, never to the casting of the
/// app, and nobody hears of it. Without members to choose from there is only
/// the free name. Completes when it is closed.
Future<void> pickWishes(
  BuildContext context, {
  required StoryDesk story,
  required String figure,
}) {
  final size = MediaQuery.sizeOf(context);
  final surface = Theme.of(context).colorScheme.surface;
  final messenger = ScaffoldMessenger.of(context);
  final everybody = story.controller?.members.isNotEmpty ?? false;
  Widget picker() => _WishPicker(
    story: story,
    figure: figure,
    messenger: messenger,
    everybody: everybody,
  );
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SizedBox(
        height: everybody ? MediaQuery.sizeOf(context).height * .92 : null,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: picker(),
        ),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: surface,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 560,
        height: everybody ? min(size.height * .85, 800) : null,
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.xl),
          child: picker(),
        ),
      ),
    ),
  );
}

/// What to know about a person before they get [figure] as well: the parts
/// they have or are wished for, and the scenes in which they would be two at
/// once ([clash]). Null when there is nothing to say.
({String text, bool clash})? wishHint(
  WishCast cast,
  Figure figure,
  int personId,
) {
  final lines = <String>[];
  final clashes = cast.clashesOf(figure, personId);
  for (final certain in [true, false]) {
    final scenes = <SourceScene>{}, others = <String>{};
    for (final clash in clashes) {
      if (clash.certain != certain) continue;
      scenes.add(clash.scene);
      others.add(_nameOf(clash.other));
    }
    if (scenes.isEmpty) continue;
    lines.add(
      '${_inScenes(scenes)} ${certain ? 'doppelt' : 'vielleicht doppelt'}: '
      'dort auch ${_list(others)}',
    );
  }
  final clashing = {for (final clash in clashes) clash.other.ref};
  final plays = <String>[], first = <String>[], later = <String>[];
  for (final part in cast.partsOf(personId, but: figure)) {
    if (clashing.contains(part.figure.ref)) continue;
    (!part.plays
            ? later
            : part.cast.origin == CastOrigin.wish
            ? first
            : plays)
        .add(_nameOf(part.figure));
  }
  final rest = [
    if (plays.isNotEmpty) 'Spielt ${_list(plays)}',
    if (first.isNotEmpty) 'Wunsch für ${_list(first)}',
    if (later.isNotEmpty) 'Weiterer Wunsch für ${_list(later)}',
  ];
  if (rest.isNotEmpty) lines.add(rest.join(' · '));
  return lines.isEmpty
      ? null
      : (text: lines.join('\n'), clash: clashes.isNotEmpty);
}

String _nameOf(Figure figure) =>
    figure.name.trim().isEmpty ? 'eine Figur ohne Namen' : figure.name.trim();

String _list(Iterable<String> words) {
  final all = words.toList();
  return all.length < 2
      ? all.join()
      : '${all.take(all.length - 1).join(', ')} und ${all.last}';
}

/// 'In Szene 1 und 3', of many only how many.
String _inScenes(Set<SourceScene> scenes) {
  final numbers = [for (final scene in scenes) scene.number];
  return numbers.length > 3 || numbers.any((n) => n.isEmpty)
      ? 'In ${numbers.length == 1 ? 'einer Szene' : '${numbers.length} Szenen'}'
      : 'In Szene ${_list(numbers)}';
}

class _WishPicker extends StatefulWidget {
  const _WishPicker({
    required this.story,
    required this.figure,
    required this.messenger,
    required this.everybody,
  });
  final StoryDesk story;
  final String figure;

  /// Of the page behind.
  final ScaffoldMessengerState messenger;

  /// There are members to choose from.
  final bool everybody;

  @override
  State<_WishPicker> createState() => _WishPickerState();
}

class _WishPickerState extends State<_WishPicker> {
  final _search = TextEditingController();
  String _query = '';

  /// So that a row keeps the focus when it moves.
  final _rows = <int, GlobalKey>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _write(FigureCast cast, List<int> people) {
    final there = {for (final m in cast.wishes) '${m.id}'};
    widget.story.editor.wishFor(cast.figure.ref, [
      for (final id in people) '$id',
      // Whoever is gone may come back.
      for (final id in cast.figure.people)
        if (!there.contains(id)) id,
    ]);
  }

  void _toggle(FigureCast cast, int id) {
    final now = [for (final m in cast.wishes) m.id];
    if (!now.remove(id)) now.add(id);
    _write(cast, now);
  }

  void _move(FigureCast cast, TheaterMember member, int to) {
    final now = [
      for (final m in cast.wishes)
        if (m.id != member.id) m.id,
    ]..insert(to, member.id);
    _write(cast, now);
    announce(context, '${member.name}: ${to + 1}. Wunsch');
  }

  void _writeGuest(FigureCast cast, String name) =>
      widget.story.editor.writeFigure(cast.figure.ref, {'guest': name});

  void _find(String query) => setState(() => _query = query.trim());

  bool _found(TheaterMember member) {
    if (_query.isEmpty) return true;
    final words = normalizeName(_query);
    return words.isEmpty
        ? member.name.toLowerCase().contains(_query.toLowerCase())
        : words.split(' ').every(normalizeName(member.name).contains);
  }

  static bool _hasWish(FigureCast cast) =>
      cast.wishes.isNotEmpty || cast.figure.guest.trim().isNotEmpty;

  void _leaveOpen(FigureCast cast) {
    final wished = _hasWish(cast), name = cast.figure.name.trim();
    Navigator.pop(context);
    if (!wished) return;
    widget.story.editor.wishFor(cast.figure.ref, const [], guest: '');
    final settled =
        cast.isCast || (cast.figure.role?.actor.trim().isNotEmpty ?? false);
    showUndo(
      widget.messenger,
      widget.story.editor,
      settled
          ? 'Wunsch entfernt'
          : '${name.isEmpty ? 'Die Figur' : name} bleibt offen',
    );
  }

  @override
  Widget build(BuildContext context) => StoryBuilder(
    editor: widget.story.editor,
    builder: (context, book) => WishCastBuilder(
      story: widget.story,
      book: book,
      builder: (context, all) {
        final cast = all.castOf(widget.figure);
        return cast == null ? _gone(context) : _page(context, all, cast);
      },
    ),
  );

  Widget _gone(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsets.all(StageSpace.page(context)),
        child: const EmptyRow('Diese Figur gibt es nicht mehr.'),
      ),
      BottomActionBar(
        action: FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ),
    ],
  );

  Widget _page(BuildContext context, WishCast all, FigureCast cast) {
    final inset = EdgeInsets.symmetric(horizontal: StageSpace.page(context));
    final searching = _query.isNotEmpty;
    final leaveOpen = Text(cast.isCast ? 'Ohne Wunsch lassen' : 'Offen lassen');
    final wished = _hasWish(cast);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          fit: widget.everybody ? FlexFit.tight : FlexFit.loose,
          child: CustomScrollView(
            shrinkWrap: !widget.everybody,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              // What is found gets the little room above the keyboard.
              _SteadySliver(
                child: searching
                    ? const SizedBox(width: double.infinity)
                    : Padding(padding: inset, child: _top(context, all, cast)),
              ),
              if (widget.everybody) ...[
                PinnedHeaderSliver(
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                    child: Padding(
                      padding: inset.copyWith(
                        top: searching ? 0 : StageSpace.l,
                        bottom: StageSpace.s,
                      ),
                      child: SearchField(
                        controller: _search,
                        hint: StageText.isLarge(context)
                            ? 'Suchen'
                            : 'Name suchen',
                        autofocus: hasKeyboard,
                        onChanged: _find,
                      ),
                    ),
                  ),
                ),
                ..._people(context, all, cast, inset),
              ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.everybody ? StageSpace.xl : StageSpace.l,
                ),
              ),
            ],
          ),
        ),
        BottomActionBar(
          secondary: wished
              ? OutlinedButton(
                  onPressed: () => _leaveOpen(cast),
                  child: leaveOpen,
                )
              : null,
          action: wished
              ? FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Fertig'),
                )
              : FilledButton(
                  onPressed: () => _leaveOpen(cast),
                  child: leaveOpen,
                ),
        ),
      ],
    );
  }

  // ------------------------------------------------- What is chosen so far

  Widget _top(BuildContext context, WishCast all, FigureCast cast) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final name = cast.figure.name.trim();
    final settled = switch (cast.origin) {
      CastOrigin.cast =>
        'Besetzt ist ${cast.name}. Ein Wunsch ändert daran nichts.',
      CastOrigin.script => 'In der Rollenliste steht ${cast.name}.',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: WholeText(
            name.isEmpty
                ? 'Wen siehst du in dieser Figur?'
                : 'Wen siehst du als $name?',
            style: StageText.spotlight.copyWith(color: scheme.onSurface),
          ),
        ),
        const SizedBox(height: StageSpace.xs),
        WholeText(
          'Das steht nur in der Story, niemand wird benachrichtigt.',
          style: quiet,
        ),
        if (settled != null)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: WholeText(
              settled,
              style: quiet.copyWith(color: scheme.onSurface),
            ),
          ),
        const SizedBox(height: StageSpace.l),
        RowSheet(
          children: [
            for (final (i, member) in cast.wishes.indexed)
              KeyedSubtree(
                key: _rows[member.id] ??= GlobalKey(),
                child: _chosen(context, all, cast, member, i),
              ),
            _guest(context, cast),
          ],
        ),
      ],
    );
  }

  Widget _chosen(
    BuildContext context,
    WishCast all,
    FigureCast cast,
    TheaterMember member,
    int i,
  ) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final hint = wishHint(all, cast.figure, member.id);
    final style = StageText.row.copyWith(color: scheme.onSurface);
    final who = Row(
      children: [
        _PlacedFace(
          place: i + 1,
          face: PersonFace(
            name: member.name,
            member: member,
            controller: widget.story.controller,
          ),
        ),
        const SizedBox(width: StageSpace.m),
        Expanded(
          child: WholeWords(
            texts: [
              (member.name, style),
              if (hint != null) (hint.text, StageText.note),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(member.name, style: style),
                if (hint != null && hint.clash)
                  Text(
                    hint.text.split('\n').first,
                    style: _hintStyle(context, hint.clash),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    final buttons = [
      if (cast.wishes.length > 1)
        IconButton(
          tooltip: i == 0 ? 'Weiter nach hinten' : 'Weiter nach vorn',
          onPressed: () => _move(cast, member, i == 0 ? 1 : i - 1),
          icon: Icon(
            i == 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 20,
          ),
        ),
      IconButton(
        tooltip: 'Entfernen',
        onPressed: () => _toggle(cast, member.id),
        icon: const Icon(Icons.close_rounded, size: 20),
      ),
    ];
    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(12, large ? 12 : 4, 4, 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: large
            ? Column(
                children: [
                  _draggable(context, cast, member, who),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: buttons,
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: _draggable(context, cast, member, who)),
                  ...buttons,
                ],
              ),
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: DragTarget<_Wish>(
        onWillAcceptWithDetails: (details) => details.data.id != member.id,
        onAcceptWithDetails: (details) => _move(
          cast,
          cast.wishes.firstWhere((m) => m.id == details.data.id),
          i,
        ),
        builder: (context, over, _) => DecoratedBox(
          decoration: BoxDecoration(
            color: over.isEmpty
                ? null
                : StageTheme.selectedTint(theme.brightness),
            borderRadius: StageRadius.sheetAll,
          ),
          child: row,
        ),
      ),
    );
  }

  /// Dragged onto another one it takes that place. The buttons do the same.
  Widget _draggable(
    BuildContext context,
    FigureCast cast,
    TheaterMember member,
    Widget child,
  ) {
    if (cast.wishes.length < 2) return child;
    final dragged = Material(
      elevation: 6,
      borderRadius: StageRadius.controlAll,
      color: Theme.of(context).cardTheme.color,
      child: Padding(
        padding: const EdgeInsets.all(StageSpace.s),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PersonFace(
              name: member.name,
              member: member,
              controller: widget.story.controller,
            ),
            const SizedBox(width: StageSpace.m),
            Text(member.name, style: StageText.row),
          ],
        ),
      ),
    );
    final faded = Opacity(opacity: .4, child: child);
    return hasKeyboard
        ? Draggable(
            data: _Wish(member.id),
            maxSimultaneousDrags: 1,
            feedback: dragged,
            childWhenDragging: faded,
            child: MouseRegion(cursor: SystemMouseCursors.grab, child: child),
          )
        : LongPressDraggable(
            data: _Wish(member.id),
            maxSimultaneousDrags: 1,
            feedback: dragged,
            childWhenDragging: faded,
            child: child,
          );
  }

  Widget _guest(BuildContext context, FigureCast cast) {
    final name = cast.figure.guest;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            _PlacedFace(
              place: name.trim().isEmpty ? null : cast.wishes.length + 1,
              face: PersonFace(name: name),
            ),
            const SizedBox(width: StageSpace.m - InlineField.inset),
            Expanded(
              child: InlineField(
                key: const ValueKey('wish-guest'),
                value: name,
                label: 'Jemand außerhalb der App',
                // Unseen, a long hint would still take its lines.
                hint: name.isEmpty ? 'Jemand außerhalb der App' : null,
                style: StageText.row.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                maxLength: cardFieldLimit('guest'),
                onChanged: (value) => _writeGuest(cast, value),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static TextStyle _hintStyle(BuildContext context, bool clash) {
    final theme = Theme.of(context);
    return StageText.note.copyWith(
      color: clash
          ? StageTheme.amberTone.of(theme.brightness)
          : theme.colorScheme.onSurfaceVariant,
    );
  }

  // --------------------------------------------------- Whom to choose from

  List<Widget> _people(
    BuildContext context,
    WishCast all,
    FigureCast cast,
    EdgeInsets inset,
  ) {
    final free = <TheaterMember>[], busy = <TheaterMember>[];
    for (final member in all.members) {
      if (!_found(member)) continue;
      (all.clashesOf(cast.figure, member.id).isEmpty ? free : busy).add(member);
    }
    if (free.isEmpty && busy.isEmpty) {
      return [
        SliverPadding(
          padding: inset,
          sliver: SliverToBoxAdapter(child: _nobody(context, cast)),
        ),
      ];
    }
    final places = {for (final (i, m) in cast.wishes.indexed) m.id: i + 1};
    List<Widget> group(String title, List<TheaterMember> people) => [
      if (people.isNotEmpty) ...[
        SliverPadding(
          padding: inset,
          sliver: SliverToBoxAdapter(
            child: SectionHead(title, top: StageSpace.l),
          ),
        ),
        SliverRowSheet.builder(
          padding: inset,
          itemCount: people.length,
          itemBuilder: (context, i) =>
              _person(context, all, cast, people[i], places[people[i].id]),
        ),
      ],
    ];
    return [
      ...group(busy.isEmpty ? 'Ensemble' : _freeIn(all, cast.figure), free),
      ...group(free.isEmpty ? 'Schon dabei' : 'Dort schon dabei', busy),
    ];
  }

  static String _freeIn(WishCast all, Figure figure) {
    final numbers = [for (final scene in all.scenesOf(figure)) scene.number];
    return numbers.length > 3 || numbers.any((n) => n.isEmpty)
        ? 'Frei in allen ${numbers.length} Szenen'
        : 'Frei in Szene ${_list(numbers)}';
  }

  Widget _person(
    BuildContext context,
    WishCast all,
    FigureCast cast,
    TheaterMember member,
    int? place,
  ) {
    final hint = wishHint(all, cast.figure, member.id);
    return SheetRow(
      key: ValueKey(member.id),
      leading: PersonFace(
        name: member.name,
        member: member,
        controller: widget.story.controller,
        radius: 20,
      ),
      title: member.name,
      subtitle: hint?.text,
      subtitleWidget: hint == null
          ? null
          : Text(hint.text, style: _hintStyle(context, hint.clash)),
      trailing: _Place(place),
      checked: place != null,
      onTap: () => _toggle(cast, member.id),
    );
  }

  Widget _nobody(BuildContext context, FigureCast cast) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: StageSpace.s),
      EmptyRow('Niemand in der App heißt „$_query“.'),
      OutlinedButton(
        onPressed: () {
          _writeGuest(cast, _query);
          _search.clear();
          _find('');
        },
        child: Text('„$_query“ als Namen eintragen'),
      ),
    ],
  );
}

/// What is dragged: a member among the wishes.
class _Wish {
  const _Wish(this.id);
  final int id;
}

/// The place among the wishes, or an empty ring.
class _Place extends StatelessWidget {
  const _Place(this.place, {this.size = 24});
  final int? place;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final place = this.place;
    return Semantics(
      label: place == null ? null : '$place. Wunsch',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: place == null ? null : scheme.primary,
            border: place == null
                ? Border.all(color: scheme.outline, width: 1.5)
                : null,
          ),
          child: SizedBox.square(
            dimension: size,
            child: place == null
                ? null
                : Center(
                    child: MediaQuery.withNoTextScaling(
                      child: Text(
                        '$place',
                        style: StageText.small.copyWith(
                          height: 1,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A face with its place at the corner, as wide as the start of a [SheetRow].
class _PlacedFace extends StatelessWidget {
  const _PlacedFace({required this.place, required this.face});
  final int? place;
  final PersonFace face;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: SheetRow.leadingSize,
    child: Center(
      heightFactor: 1,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          face,
          if (place != null)
            PositionedDirectional(
              end: -8,
              bottom: -7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).cardTheme.color,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: _Place(place, size: 17),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Grows and shrinks without moving what is below it, once the list has been
/// scrolled: the row somebody has just tapped stays under the finger.
class _SteadySliver extends SingleChildRenderObjectWidget {
  const _SteadySliver({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSteady();
}

class _RenderSteady extends RenderSliverToBoxAdapter {
  double? _height;

  @override
  void performLayout() {
    super.performLayout();
    final before = _height, now = child?.size.height ?? 0;
    _height = now;
    if (before == null || constraints.scrollOffset <= 0) return;
    final shift = max(now - before, -constraints.scrollOffset);
    if (shift != 0) geometry = SliverGeometry(scrollOffsetCorrection: shift);
  }
}
