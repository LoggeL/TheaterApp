import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../../scripts/data/story_sharing.dart';
import '../../planning/planning_parts.dart' show hasKeyboard;
import 'sharing_frame.dart';

/// Makes some of the [people] reviewers of the play. Nothing is sent before
/// „Hinzufügen“.
class ReviewerPicker extends StatefulWidget {
  const ReviewerPicker({
    super.key,
    required this.people,
    required this.face,
    required this.send,
    required this.onRefused,
    required this.onClose,
  });
  final List<StoryPerson> people;
  final Widget Function(StoryPerson person) face;
  final Future<void> Function(List<StoryPerson> people) send;
  final ValueChanged<String> onRefused;
  final VoidCallback onClose;

  @override
  State<ReviewerPicker> createState() => _ReviewerPickerState();
}

class _ReviewerPickerState extends State<ReviewerPicker> with SharingPage {
  final _search = TextEditingController();
  late List<String> _words = const [];
  final _ids = <int>{};

  @override
  void refused(String message) => widget.onRefused(message);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _close() {
    if (!busy) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final person in widget.people)
        if (_words.every(normalizeName(person.name).contains)) person,
    ];
    final chosen = [
      for (final person in widget.people)
        if (_ids.contains(person.id)) person,
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: SharingFrame(
        title: 'Reviewer hinzufügen',
        onBack: _close,
        header: SearchField(
          controller: _search,
          hint: StageText.isLarge(context) ? 'Suchen' : 'Name suchen',
          autofocus: hasKeyboard,
          onChanged: (query) =>
              setState(() => _words = normalizeName(query).split(' ')),
        ),
        footer: BottomActionBar(
          message: busy
              ? 'Wird gespeichert …'
              : error != null
              ? 'Nicht gespeichert'
              : chosen.isEmpty
              ? 'Noch niemand gewählt'
              : Fmt.count(chosen.length, 'Person', 'Personen'),
          action: FilledButton(
            key: const ValueKey('reviewer-save'),
            onPressed: busy || chosen.isEmpty
                ? null
                : () => run(() => widget.send(chosen)),
            child: const Text('Hinzufügen'),
          ),
        ),
        child: CustomScrollView(
          controller: scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: SharingFrame.inset,
              sliver: SliverList.list(
                children: [
                  ...problem(),
                  if (found.isEmpty) const EmptyRow('Niemand gefunden.'),
                ],
              ),
            ),
            SliverRowSheet.builder(
              padding: SharingFrame.inset,
              itemCount: found.length,
              itemBuilder: (_, i) => _person(context, found[i]),
            ),
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(
                StageSpace.l,
                0,
                StageSpace.l,
                StageSpace.xl,
              ),
              sliver: SliverToBoxAdapter(
                child: PageNote(
                  'Reviewer bekommen eine Mitteilung, sobald es etwas zu lesen '
                  'gibt.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _person(BuildContext context, StoryPerson person) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = _ids.contains(person.id);
    return SheetRow(
      key: ValueKey('person-${person.id}'),
      leading: widget.face(person),
      title: person.name,
      trailing: Icon(
        chosen
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked_rounded,
        color: chosen ? scheme.primary : scheme.onSurfaceVariant,
      ),
      checked: chosen,
      onTap: busy
          ? null
          : () => setState(
              () => chosen ? _ids.remove(person.id) : _ids.add(person.id),
            ),
    );
  }
}
