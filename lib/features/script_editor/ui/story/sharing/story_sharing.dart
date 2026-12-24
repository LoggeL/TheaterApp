import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/story/story_access.dart';
import '../../planning/planning_parts.dart' show hasKeyboard;
import '../wishes/person_label.dart' show PersonFace;
import 'share_editor.dart';
import 'sharing_frame.dart';

/// Lets the owner of the story of [productionId] choose who else sees which
/// parts of it: a sheet on phones, a dialog on wider windows. Everything goes
/// to the server at once, person by person. Completes when it is closed.
Future<void> showStorySharing(
  BuildContext context,
  AppController controller, {
  required String productionId,
  required String title,
}) => openSharing(
  context,
  _StorySharing(
    controller: controller,
    productionId: productionId,
    title: title,
  ),
);

class _StorySharing extends StatefulWidget {
  const _StorySharing({
    required this.controller,
    required this.productionId,
    required this.title,
  });
  final AppController controller;
  final String productionId, title;

  @override
  State<_StorySharing> createState() => _StorySharingState();
}

class _StorySharingState extends State<_StorySharing> {
  StoryShares? _shares;
  Object? _error;

  /// Looking for somebody new.
  bool _picking = false;

  /// Whose share is open.
  int? _personId;

  /// What was just done, or could not be.
  ({String text, bool failed})? _note;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final shares = await widget.controller.storyShares(widget.productionId);
      if (mounted) setState(() => _shares = shares);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _send(
    StoryReader person,
    Set<StoryArea> areas, {
    required bool writes,
  }) async {
    final shares = await widget.controller.shareStory(
      widget.productionId,
      personId: person.id,
      areas: areas,
      writes: writes,
    );
    if (!mounted) return;
    setState(() {
      _shares = shares;
      _personId = null;
      _note = (
        text: areas.isEmpty
            ? '${person.name} sieht nichts mehr von der Story.'
            : 'Freigabe für ${person.name} gespeichert.',
        failed: false,
      );
    });
  }

  /// Looks what has changed; whoever is no longer there cannot stay open.
  Future<void> _refused(String message) async {
    await _load();
    final open = _personId;
    if (!mounted || open == null) return;
    if (_shares?.people.any((p) => p.id == open) ?? true) return;
    setState(() {
      _personId = null;
      _note = (text: message, failed: true);
    });
  }

  void _open(StoryReader person) => setState(() {
    _picking = false;
    _personId = person.id;
    _note = null;
  });

  @override
  Widget build(BuildContext context) {
    final shares = _shares;
    if (shares == null) return _overview(null);
    final person = shares.people.where((p) => p.id == _personId).firstOrNull;
    if (person != null) {
      final production = widget.controller.productionById(widget.productionId);
      return ShareEditor(
        key: ValueKey('share-editor-${person.id}'),
        person: person,
        saved: shares.of(person.id),
        // A server up to 0.21.0 only keeps plays secret that were created here.
        isSecret: switch (production) {
          final p? => p.scriptSecret || p.scriptDraft,
          null => false,
        },
        send: (areas, {required writes}) =>
            _send(person, areas, writes: writes),
        onRefused: _refused,
        onClose: () => setState(() => _personId = null),
      );
    }
    return _picking
        ? _PersonSearch(
            people: shares.others.toList(),
            face: _face,
            onPicked: _open,
            onClose: () => setState(() => _picking = false),
          )
        : _overview(shares);
  }

  Widget _face(StoryReader person) => PersonFace(
    name: person.name,
    member: widget.controller.memberById(person.id),
    controller: widget.controller,
    radius: 22,
  );

  Widget _overview(StoryShares? shares) {
    final readers = shares?.readers.toList() ?? const [];
    return SharingFrame(
      title: 'Story freigeben',
      subtitle: widget.title,
      child: ListView(
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          const WholeText(
            'Diese Story gehört dir. In der App sieht sie sonst niemand, auch '
            'kein Admin, außer du gibst hier etwas frei.',
            style: TextStyle(fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: StageSpace.l),
          if (_note case final note?) ...[
            Semantics(
              liveRegion: true,
              child: NoticeBar(
                note.text,
                key: const ValueKey('share-note'),
                icon: note.failed
                    ? Icons.error_outline_rounded
                    : Icons.check_rounded,
                tone: note.failed ? NoticeTone.error : NoticeTone.neutral,
              ),
            ),
            const SizedBox(height: StageSpace.l),
          ],
          if (shares != null) ...[
            if (readers.isEmpty)
              const EmptyRow('Noch für niemanden freigegeben.'),
            RowSheet(
              children: [
                for (final person in readers)
                  _reader(person, shares.of(person.id)),
                if (shares.others.isNotEmpty)
                  SheetRow(
                    key: const ValueKey('share-add'),
                    icon: Icons.person_add_outlined,
                    title: 'Person hinzufügen',
                    onTap: () => setState(() {
                      _picking = true;
                      _note = null;
                    }),
                  ),
              ],
            ),
            if (shares.people.isEmpty)
              const PageNote('Außer dir hat noch niemand Zugang zur App.'),
          ] else if (_error case final error?)
            LoadError(message: sharingProblem(error), onRetry: _load)
          else
            const LoadingRows(count: 3),
        ],
      ),
    );
  }

  Widget _reader(StoryReader person, StoryAccess access) => SheetRow(
    key: ValueKey('share-${person.id}'),
    leading: _face(person),
    title: person.name,
    subtitle: [
      // Without the right to edit scripts they only read, whatever was meant.
      access.writes && person.editor ? 'Co-Autor' : 'Liest',
      storyAreasText(access.areas),
    ].join(' · '),
    onTap: () => _open(person),
  );
}

/// Everybody the story is not shared with yet.
class _PersonSearch extends StatefulWidget {
  const _PersonSearch({
    required this.people,
    required this.face,
    required this.onPicked,
    required this.onClose,
  });
  final List<StoryReader> people;
  final Widget Function(StoryReader person) face;
  final ValueChanged<StoryReader> onPicked;
  final VoidCallback onClose;

  @override
  State<_PersonSearch> createState() => _PersonSearchState();
}

class _PersonSearchState extends State<_PersonSearch> {
  final _search = TextEditingController();
  late List<StoryReader> _found = widget.people;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _find(String query) {
    final words = normalizeName(query).split(' ');
    setState(
      () => _found = [
        for (final person in widget.people)
          if (words.every(normalizeName(person.name).contains)) person,
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.onClose();
    },
    child: SharingFrame(
      title: 'Person hinzufügen',
      onBack: widget.onClose,
      header: SearchField(
        controller: _search,
        hint: StageText.isLarge(context) ? 'Suchen' : 'Name suchen',
        autofocus: hasKeyboard,
        onChanged: _find,
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (_found.isEmpty)
            const SliverPadding(
              padding: SharingFrame.inset,
              sliver: SliverToBoxAdapter(child: EmptyRow('Niemand gefunden.')),
            ),
          SliverRowSheet.builder(
            padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
            itemCount: _found.length,
            itemBuilder: (_, i) => SheetRow(
              key: ValueKey('share-person-${_found[i].id}'),
              leading: widget.face(_found[i]),
              title: _found[i].name,
              subtitle: _found[i].editor
                  ? 'Kann lesen oder mitschreiben'
                  : 'Kann nur lesen',
              onTap: () => widget.onPicked(_found[i]),
            ),
          ),
        ],
      ),
    ),
  );
}
