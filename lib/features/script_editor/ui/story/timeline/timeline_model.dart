import 'dart:math' as math;

import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_edits.dart';
import '../../../domain/story/story_rank.dart';
import 'scene_time.dart';

/// The events of a play in the order of its world, and what there is to say
/// about them beside the scenes, which have an order of their own.
class Timeline {
  Timeline.of(this.book) {
    for (final event in events) {
      if (event.scene.isNotEmpty) _shown.add(event.scene);
    }
    var run = 0;
    for (final (i, event) in events.indexed) {
      if (i > 0 && !_sameTime(events[i - 1], event)) run++;
      _runs[event.id] = run;
    }
  }
  final StoryBook book;
  final _shown = <String>{};

  /// Which events in a row have the same time.
  final _runs = <String, int>{};

  List<StoryCard> get events => book.events;

  /// The scenes of the play that no event leads to yet.
  late final missing = [
    for (final scene in book.scenes)
      if (!_shown.contains(scene.id)) scene,
  ];

  /// How many events can be seen in a scene that is played.
  late final onStage = events.where((e) => _played(e) != null).length;

  SourceScene? _played(StoryCard event) {
    final scene = book.scene(event.scene);
    return scene == null || scene.parked ? null : scene;
  }

  static bool _sameTime(StoryCard a, StoryCard b) =>
      timeOf(a).isNotEmpty && timeOf(a) == timeOf(b);
  static String timeOf(StoryCard event) => event['when'].trim();

  /// Where the play begins, when something has happened before: the place in
  /// [events] of what its first scene shows.
  late final int? _curtain = () {
    final first = book.scenes.firstOrNull?.id;
    if (first == null) return null;
    final at = events.indexWhere(
      (e) => e.scene == first && !_detours.containsKey(e.id),
    );
    return at > 0 ? at : null;
  }();

  /// The events whose scenes are not played in the order of the world, in
  /// words.
  late final Map<String, String> _detours = _findDetours();

  /// The longest run of events that is also played in its order is how the
  /// play is told; what is not in it looks back or ahead. Of two that are as
  /// long, the one that begins earlier in the play is the present, so that a
  /// single swap reads as a look back.
  Map<String, String> _findDetours() {
    final shown = [
      for (final event in events)
        if (_played(event) case final scene?)
          (id: event.id, scene: scene, at: book.sceneIndex(scene.id)),
    ];
    final length = List.filled(shown.length, 1);
    for (var i = shown.length - 1; i >= 0; i--) {
      for (var j = i + 1; j < shown.length; j++) {
        if (shown[j].at >= shown[i].at) {
          length[i] = math.max(length[i], length[j] + 1);
        }
      }
    }
    final told = <int>{};
    var left = length.fold(0, math.max);
    for (var from = 0, least = 0; left > 0; left--) {
      int? next;
      for (var i = from; i < shown.length; i++) {
        if (length[i] == left &&
            shown[i].at >= least &&
            (next == null || shown[i].at < shown[next].at)) {
          next = i;
        }
      }
      told.add(next!);
      from = next + 1;
      least = shown[next].at;
    }
    if (told.length == shown.length) return const {};
    String name(SourceScene scene) => scene.number.isNotEmpty
        ? 'Szene ${scene.number}'
        : '„${StoryBook.sceneLabel(scene)}“';
    return {
      for (final (i, event) in shown.indexed)
        if (!told.contains(i))
          event.id: () {
            // What is played before although it happens later, and the
            // opposite; there is only one of both.
            final back = [
              for (final j in told)
                if (j > i && shown[j].at < event.at) shown[j],
            ]..sort((a, b) => b.at.compareTo(a.at));
            if (back.firstOrNull case final before?) {
              return 'Rückblende: im Stück erst nach ${name(before.scene)} '
                  'zu sehen';
            }
            final ahead = [
              for (final j in told)
                if (j < i && shown[j].at > event.at) shown[j],
            ]..sort((a, b) => a.at.compareTo(b.at));
            return 'Vorgriff: im Stück schon vor ${name(ahead.first.scene)} '
                'zu sehen';
          }(),
    };
  }

  /// Whether the play is not told in the order of its world.
  int get detours => _detours.length;

  late final _speakers = () {
    final speakers = <String, Set<String>>{};
    for (final block in book.source.blocks) {
      if (block.roles.isEmpty) continue;
      (speakers[block.sceneId] ??= {}).addAll(block.roles);
    }
    return speakers;
  }();

  bool _names(StoryCard event, String figure) =>
      event.links.any((link) => book.samePlace(link, figure));
  bool _hears(StoryCard event, Figure? figure) =>
      figure?.role != null &&
      (_speakers[event.scene]?.contains(figure!.role!.id) ?? false);

  /// Whether the character (a link) has part in it: named there, or speaking
  /// in the scene that shows it.
  bool concerns(StoryCard event, String figure) =>
      _names(event, figure) || _hears(event, book.figure(figure));

  /// The events as they stand on the page, of [figure] only when it is given.
  /// While somebody writes a time, [held] keeps its group together and apart
  /// from others that happen to read the same for a moment.
  List<TimelineRow> rows({String? figure, HeldTime? held}) {
    final person = figure == null ? null : book.figure(figure);
    final rows = <TimelineRow>[], heads = <int>[];
    final from = figure == null ? _curtain : null;
    StoryCard? before;
    for (final (i, event) in events.indexed) {
      if (figure != null && !concerns(event, figure)) continue;
      final opens = _opens(before, event, held);
      if (opens) heads.add(rows.length);
      final scene = book.scene(event.scene);
      final links = <String, StoryPlace>{};
      for (final ref in event.links) {
        final place = book.place(ref);
        if (place != null && place.scene?.id != (scene?.id ?? '')) {
          links.putIfAbsent(place.ref, () => place);
        }
      }
      rows.add(
        TimelineRow(
          event: event,
          opens: opens,
          asks:
              opens &&
              before != null &&
              timeOf(event).isEmpty &&
              timeOf(before).isNotEmpty,
          scene: scene == null ? null : _placeOf(scene, event),
          links: links.values.toList(),
          curtain: i == from,
          facts: [
            if (scene?.parked ?? false)
              'Die Szene liegt in der Ablage'
            else
              ?_detours[event.id],
            if (person != null && !_names(event, figure!))
              '${person.name} kommt in der Szene zu Wort',
          ],
        ),
      );
      before = event;
    }
    for (final (i, head) in heads.indexed) {
      final end = heads.elementAtOrNull(i + 1) ?? rows.length;
      rows[head]._together = held?.first == rows[head].event.id
          ? held!.ids
          : _together(rows.sublist(head, end));
    }
    return rows;
  }

  /// Called by its number only where the event is called like the scene.
  StoryPlace _placeOf(SourceScene scene, StoryCard event) => StoryPlace(
    ref: sceneRef(scene.id),
    label: scene.number.isNotEmpty && scene.title.trim() == event.title.trim()
        ? 'Szene ${scene.number}'
        : StoryBook.sceneLabel(scene),
    scene: scene,
  );

  /// With what a filter hides between them.
  List<String> _together(List<TimelineRow> group) {
    final runs = {for (final row in group) _runs[row.event.id]};
    return timeOf(group.first.event).isEmpty
        ? [group.first.event.id]
        : [
            for (final event in events)
              if (runs.contains(_runs[event.id])) event.id,
          ];
  }

  static bool _opens(StoryCard? before, StoryCard event, HeldTime? held) {
    if (before == null || event.id == held?.first) return true;
    final a = held?.ids.contains(before.id) ?? false;
    final b = held?.ids.contains(event.id) ?? false;
    if (a != b) return true;
    return a ? timeOf(before) != timeOf(event) : !_sameTime(before, event);
  }
}

/// The time that is being written: its field stands at [first] and speaks for
/// all [ids].
typedef HeldTime = ({String first, List<String> ids});

/// One event as the page shows it.
class TimelineRow {
  TimelineRow({
    required this.event,
    required this.opens,
    required this.asks,
    required this.scene,
    required this.links,
    required this.curtain,
    required this.facts,
  });
  final StoryCard event;

  /// Whether its time stands beside it, for itself and those after it that
  /// have the same.
  final bool opens;

  /// Whether to ask for the time, as the one before it does not hold here.
  final bool asks;
  final StoryPlace? scene;
  final List<StoryPlace> links;

  /// The play begins with it.
  final bool curtain;

  /// Quiet lines about the place it has in the play.
  final List<String> facts;

  /// Whom the time at [opens] is for.
  List<String> get together => _together;
  List<String> _together = const [];

  /// Nothing has been written; only [figure], who is filtered by, is linked.
  bool isBlank(String? figure) =>
      event.title.trim().isEmpty &&
      event.text.trim().isEmpty &&
      event['when'].trim().isEmpty &&
      event.scene.isEmpty &&
      event.links.every((link) => link == figure);

  /// Whether [other] looks the same, so that it need not be built again.
  bool same(TimelineRow other) {
    bool places(List<StoryPlace> a, List<StoryPlace> b) =>
        a.length == b.length &&
        a.indexed.every(
          (e) => e.$2.ref == b[e.$1].ref && e.$2.label == b[e.$1].label,
        );
    return identical(event, other.event) &&
        opens == other.opens &&
        asks == other.asks &&
        curtain == other.curtain &&
        together.length == other.together.length &&
        facts.join('\n') == other.facts.join('\n') &&
        places([?scene], [?other.scene]) &&
        places(links, other.links);
  }
}

/// The changes of the timeline that ask for more than one card.
extension TimelineEdits on ScriptEditor {
  static int _behind(List<StoryCard> events, String? after) {
    if (after == null) return 0;
    final at = events.indexWhere((e) => e.id == after) + 1;
    return at == 0 ? events.length : at;
  }

  /// Adds an event behind [after], or without it as the first of all.
  /// Between two of the same time it can only have that one, too.
  String insertEvent({String? after, List<String> links = const []}) =>
      together(() {
        final events = story.events, at = _behind(events, after);
        makeRoom(events, at);
        final before = at == 0 ? '' : events[at - 1]['when'];
        final next = events.elementAtOrNull(at)?['when'] ?? '';
        return addCard(
          CardKind.event,
          fields: {
            'when': before.trim() == next.trim() ? before : '',
            'links': links,
            'order': rankAfter(story.events, after),
          },
        );
      });

  /// Puts an event behind [after] or before [before]; without both at the
  /// beginning. Says whether that is another place than it had.
  bool placeEvent(String id, {String? after, String? before}) {
    if (id == after || id == before) return false;
    final events = story.events;
    final others = events.where((e) => e.id != id).toList();
    if (before != null) {
      final at = others.indexWhere((e) => e.id == before);
      if (at < 0) return false;
      after = at == 0 ? null : others[at - 1].id;
    }
    final at = _behind(others, after);
    if (events.elementAtOrNull(at)?.id == id) return false;
    moveCard(id, events, after: after);
    return true;
  }

  /// Adds an event for every scene that has none, between those of the scenes
  /// around it. Returns how many there are.
  int adoptScenes() {
    final line = Timeline.of(story), scenes = line.missing;
    if (scenes.isEmpty) return 0;
    final events = [...line.events];
    together(() {
      for (final scene in scenes) {
        final at = _slotOf(scene, events, line);
        makeRoom(events, at);
        for (var i = at; i < events.length; i++) {
          final now = card(events[i].id)!;
          if (now.order == events[i].order) break;
          events[i] = now;
        }
        final id = addCard(
          CardKind.event,
          fields: {
            'title': scene.title,
            'when': timeIn(scene.setting),
            'scene': scene.id,
            'order': rankBetween(
              at == 0 ? '' : events[at - 1].order,
              events.elementAtOrNull(at)?.order ?? '',
            ),
          },
        );
        events.insert(at, card(id)!);
      }
    });
    return scenes.length;
  }

  /// Right behind the scene played before it, else before the next one. A
  /// look back or ahead is no measure.
  static int _slotOf(SourceScene scene, List<StoryCard> events, Timeline line) {
    final at = line.book.sceneIndex(scene.id);
    int? behind, before;
    var nearest = -1;
    for (final (i, event) in events.indexed) {
      if (line._played(event) == null || line._detours.containsKey(event.id)) {
        continue;
      }
      final other = line.book.sceneIndex(event.scene);
      if (other < at && other >= nearest) {
        nearest = other;
        behind = i + 1;
      } else if (other > at) {
        before ??= i;
      }
    }
    return behind ?? before ?? events.length;
  }
}
