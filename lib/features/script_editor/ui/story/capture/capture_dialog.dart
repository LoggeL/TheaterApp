import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../desk/writing_desk.dart';
import '../kit/kit.dart';
import 'kept_message.dart';
import 'strand_choice.dart';
import 'thought.dart';

/// Takes down a thought without leaving the page one is on. [text] is what it
/// begins with, [sceneId] the scene it is likely about.
///
/// What is written and not kept waits as a draft and is there again the next
/// time, unless that begins with a [text] of its own. [onOpened] runs before
/// the message below leads to another page, for a sheet to close.
Future<void> captureThought(
  BuildContext context,
  StoryDesk story, {
  String text = '',
  String? sceneId,
  VoidCallback? onOpened,
}) async {
  final editor = story.editor;
  final messenger = ScaffoldMessenger.of(context);
  final caret = FocusManager.instance.primaryFocus;
  final me = story.controller?.user?.id;
  final draft = text.isEmpty ? ThoughtDrafts.take(editor, of: me) : null;
  final thought = draft ?? Thought(text: text);
  // A draft stays with the scene it was about.
  if (editor.story.scene(thought.sceneId ?? '') == null) {
    thought.sceneId = sceneId;
  }
  final kinds = ThoughtKind.of(editor.access.value);
  if (!kinds.contains(thought.kind)) thought.kind = kinds.first;
  final narrow = MediaQuery.sizeOf(context).width < Breakpoints.compact;
  Widget page(BuildContext _) => _Capture(
    thought: thought,
    book: editor.story,
    kinds: kinds,
    room: editor.opens(StoryArea.notebook) ? null : _least,
    isDraft: draft != null,
    narrow: narrow,
  );
  final keep = narrow
      ? await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (context) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: page(context),
          ),
        )
      : await showDialog<bool>(
          context: context,
          builder: (context) => Dialog(
            // Hangs from the top: the text stays where it is while more or
            // less stands below it.
            alignment: Alignment.topCenter,
            insetPadding: EdgeInsets.fromLTRB(
              StageSpace.xl,
              MediaQuery.sizeOf(context).height * .12,
              StageSpace.xl,
              StageSpace.xl,
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: 560, child: page(context)),
          ),
        );
  if (keep == true) {
    final (:ref, :message) = keepThought(editor, thought);
    if (context.mounted) {
      showKept(
        context,
        messenger,
        editor,
        message,
        onView: () {
          onOpened?.call();
          story.open(ref);
        },
      );
    }
  } else if (!thought.isBlank && thought.text != text) {
    ThoughtDrafts.leave(editor, thought, of: me);
    if (messenger.mounted) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Als Entwurf aufgehoben, bis du weiterschreibst'),
          ),
        );
    }
  }
  // Back to the very field one came from.
  if (caret is! FocusScopeNode &&
      (caret?.context?.mounted ?? false) &&
      !caret!.hasFocus) {
    caret.requestFocus();
  }
}

/// What every kind of thought has room for. What is longer goes on in the
/// notebook, if there is one.
const _least = 5000;

/// Takes [ids] out of the play and puts their text into the notebook, with
/// the names of who speaks. The caret does not stay in what is gone.
void moveToNotebook(
  BuildContext context,
  WritingDesk desk,
  StoryDesk story,
  List<String> ids,
) {
  if (ids.isEmpty) return;
  final gone = ids.toSet();
  if (gone.contains(desk.lineId)) desk.rest();
  final text = desk.asText(ids);
  final from = desk.scene(desk.sceneOf(ids.first) ?? '');
  final next = desk.chosen.isEmpty
      ? null
      : desk.rows
            .skip((desk.indexOf(PageRow(RowKind.line, ids.last)) ?? 0) + 1)
            .where((r) => r.kind == RowKind.line && !gone.contains(r.id))
            .firstOrNull;
  desk.clearChoice();
  final page = cutToNotebook(desk.editor, ids, text, from: from);
  if (!desk.touchKeyboard) {
    next == null ? desk.page.requestFocus() : desk.chooseOnly(next.id);
  }
  showKept(
    context,
    ScaffoldMessenger.of(context),
    desk.editor,
    ids.length == 1
        ? 'Zeile ins Notizbuch verschoben'
        : '${ids.length} Zeilen ins Notizbuch verschoben',
    onView: () => story.open(cardRef(page)),
    undo: desk.undo,
  );
}

class _Capture extends StatefulWidget {
  const _Capture({
    required this.thought,
    required this.book,
    required this.kinds,
    required this.room,
    required this.isDraft,
    required this.narrow,
  });

  /// Changed right here with every letter, so that it is there however the
  /// window is closed.
  final Thought thought;
  final StoryBook book;

  /// What it can become, and how long it may get; null for any length.
  final List<ThoughtKind> kinds;
  final int? room;
  final bool isDraft, narrow;

  @override
  State<_Capture> createState() => _CaptureState();
}

class _CaptureState extends State<_Capture> {
  late final _text = TextEditingController.fromValue(
    TextEditingValue(
      text: _thought.text,
      selection: TextSelection.collapsed(offset: _thought.text.length),
    ),
  );
  final _field = FocusNode(debugLabel: 'thought');

  /// The draft that was given up just now.
  String? _dropped;

  Thought get _thought => widget.thought;
  StoryBook get _book => widget.book;

  @override
  void dispose() {
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  void _write(String text) {
    final was = _thought.isBlank;
    _thought.text = text;
    // The rest of the window looks the same with every letter.
    if (was != _thought.isBlank || _thought.kind == ThoughtKind.figure) {
      setState(() {});
    }
  }

  void _drop() => _replace('', dropped: _thought.text);

  /// Above what was written since.
  void _fetch() =>
      _replace([_dropped!, if (!_thought.isBlank) _thought.text].join('\n\n'));

  void _replace(String text, {String? dropped}) {
    setState(() {
      _dropped = dropped;
      _thought.text = text;
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    _field.requestFocus();
  }

  void _become(ThoughtKind kind) => setState(() {
    _thought.kind = kind;
    if (kind == ThoughtKind.step) {
      _thought.strand ??= StrandPick.likely(_book, _thought.sceneId);
    }
  });

  void _keep() {
    if (!_thought.isBlank) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final narrow = widget.narrow;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Gedanke festhalten',
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): _keep,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _keep,
          const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
              _keep,
        },
        // What is chosen below leaves the caret in the text.
        child: TextFieldTapRegion(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: narrow
                    ? const EdgeInsets.symmetric(horizontal: StageSpace.l)
                    : const EdgeInsets.fromLTRB(
                        StageSpace.xl,
                        StageSpace.m,
                        StageSpace.m,
                        0,
                      ),
                child: _head(context),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: narrow
                      ? const EdgeInsets.fromLTRB(
                          StageSpace.l,
                          StageSpace.s,
                          StageSpace.l,
                          StageSpace.l,
                        )
                      : const EdgeInsets.fromLTRB(
                          StageSpace.xl,
                          StageSpace.xs,
                          StageSpace.xl,
                          StageSpace.l,
                        ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.isDraft) _draftNote(context),
                      _paper(context),
                      const SizedBox(height: StageSpace.m),
                      FilterChips<ThoughtKind>(
                        options: [
                          for (final kind in widget.kinds)
                            FilterOption(kind, kind.label),
                        ],
                        selected: _thought.kind,
                        onSelected: _become,
                      ),
                      const SizedBox(height: StageSpace.xs),
                      _details(context),
                    ],
                  ),
                ),
              ),
              if (!narrow) _foot(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button() => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: FilledButton(
      onPressed: _thought.isBlank ? null : _keep,
      child: const Text('Festhalten'),
    ),
  );

  /// On a phone the button stands on top, where no keyboard covers it.
  Widget _head(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.34,
            child: WholeText('Gedanke festhalten', style: StageText.section),
          ),
        ),
      ),
      const SizedBox(width: StageSpace.s),
      if (widget.narrow)
        _button()
      else
        IconButton(
          tooltip: 'Schließen',
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.close_rounded, size: 20),
        ),
    ],
  );

  Widget _draftNote(BuildContext context) {
    final dropped = _dropped != null;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          dropped ? 'Entwurf verworfen' : 'Dein Entwurf von vorhin',
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: dropped ? _fetch : _drop,
          child: Text(dropped ? 'Zurückholen' : 'Verwerfen'),
        ),
      ],
    );
  }

  Widget _paper(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StoryField.textStyle.copyWith(
      fontSize: 18,
      color: scheme.onSurface,
    );
    // On a phone the sheet stands on the keyboard. Where a strand is to be
    // chosen the paper gets shorter, instead of the sheet higher.
    final room =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final lines = !widget.narrow
        ? 5
        : room < 500 || _thought.kind == ThoughtKind.step
        ? 3
        : 6;
    return MergeSemantics(
      child: Semantics(
        label: 'Dein Gedanke',
        child: TextField(
          controller: _text,
          focusNode: _field,
          autofocus: true,
          onChanged: _write,
          inputFormatters: [
            if (widget.room case final room?)
              LengthLimitingTextInputFormatter(room),
          ],
          style: style,
          minLines: lines,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: switch (_thought.kind) {
              ThoughtKind.note => 'Was geht dir durch den Kopf?',
              ThoughtKind.question => 'Was weißt du noch nicht?',
              ThoughtKind.task => 'Was ist zu tun?',
              ThoughtKind.figure => 'Wie heißt sie, und wer ist das?',
              ThoughtKind.step => 'Was passiert als Nächstes?',
              ThoughtKind.scene => 'Wie heißt die Szene, und was passiert?',
            },
            hintMaxLines: 3,
            hintStyle: style.copyWith(color: scheme.onSurfaceVariant),
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: StageSpace.s),
          ),
        ),
      ),
    );
  }

  /// What the thought belongs to.
  Widget _details(BuildContext context) {
    final kind = _thought.kind;
    final quiet = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final scene = _book.place(sceneRef(_thought.sceneId ?? ''));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kind == ThoughtKind.figure && !_thought.isBlank)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: Text(
              'Name: ${figureIn(_thought.text.trim()).$1}',
              style: quiet,
            ),
          ),
        if (kind == ThoughtKind.step) ...[
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: Text('In welchem Strang?', style: quiet),
          ),
          StrandChoice(
            book: _book,
            value: _thought.strand ?? const StrandPick(),
            onChanged: (strand) => setState(() => _thought.strand = strand),
            onEnter: _field.requestFocus,
          ),
        ],
        if (scene != null && !scene.scene!.parked)
          Wrap(
            spacing: StageSpace.s,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_thought.linked)
                Text(switch (kind) {
                  ThoughtKind.scene => 'Kommt hinter',
                  ThoughtKind.step => 'Erzählt in',
                  ThoughtKind.figure => 'Kommt vor in',
                  _ => 'Gehört zu',
                }, style: quiet),
              if (_thought.linked)
                RefChip(
                  place: scene,
                  onRemove: () => setState(() => _thought.linked = false),
                )
              else
                AddChip(
                  scene.label,
                  said: 'Mit ${scene.label} verknüpfen',
                  onTap: () => setState(() => _thought.linked = true),
                ),
              if (!_thought.linked && kind == ThoughtKind.scene)
                Text('Kommt ans Ende des Stücks', style: quiet),
            ],
          ),
      ],
    );
  }

  Widget _foot(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          StageSpace.xl,
          StageSpace.s,
          StageSpace.l,
          StageSpace.s,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                hasKeyboard ? '$commandKey+Enter hält fest' : '',
                style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: StageSpace.s),
            _button(),
          ],
        ),
      ),
    );
  }
}
