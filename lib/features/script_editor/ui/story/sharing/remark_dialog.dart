import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../data/api_client.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/widgets.dart';
import '../../../../scripts/domain/scene_sharing.dart';
import '../../actions/written_guard.dart';

/// Asks for a remark on [place], or changes [remark]. It stays open with what
/// is written until [send] or [delete] has got through to the server.
Future<void> showRemarkDialog(
  BuildContext context, {
  required String place,
  String quote = '',
  StoryRemark? remark,
  required Future<void> Function(String text) send,
  Future<void> Function()? delete,
}) => showDialog<void>(
  context: context,
  builder: (_) => _RemarkDialog(
    place: place,
    quote: quote,
    before: remark?.text ?? '',
    send: send,
    delete: delete,
  ),
);

/// Why a remark is not at the server.
String _problem(Object error) => switch (error) {
  ApiException(statusCode: 0) =>
    'Keine Antwort vom Server. Dein Text bleibt hier stehen, bis er '
        'gespeichert ist.',
  _ => userMessage(error),
};

class _RemarkDialog extends StatefulWidget {
  const _RemarkDialog({
    required this.place,
    required this.quote,
    required this.before,
    required this.send,
    required this.delete,
  });
  final String place, quote, before;
  final Future<void> Function(String text) send;
  final Future<void> Function()? delete;

  @override
  State<_RemarkDialog> createState() => _RemarkDialogState();
}

class _RemarkDialogState extends State<_RemarkDialog> {
  late final _text = TextEditingController(text: widget.before);
  final _problemKey = GlobalKey();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canSave {
    final text = _text.text.trim();
    return !_busy && text.isNotEmpty && text != widget.before;
  }

  void _save() {
    if (_canSave) _run(() => widget.send(_text.text.trim()));
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _problem(error);
      });
      // The text above it may fill what the keyboard leaves of the dialog.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_problemKey.currentContext case final at?) {
          Scrollable.ensureVisible(at, alignment: 1);
        }
      });
    }
  }

  Future<void> _delete() async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Anmerkung löschen?',
      message: 'Sie verschwindet auch bei allen, die am Stück schreiben.',
      confirmLabel: 'Löschen',
    );
    if (confirmed && mounted) await _run(widget.delete!);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return PopScope(
      canPop: !_busy,
      child: WrittenGuard(
        fields: [_text],
        child: AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: const Text('Anmerkung'),
          content: SizedBox(
            width: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.place, style: quiet),
                if (widget.quote.isNotEmpty)
                  Text(
                    widget.quote,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: quiet.copyWith(fontStyle: FontStyle.italic),
                  ),
                const SizedBox(height: StageSpace.m),
                CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      control: true,
                    ): _save,
                    const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                        _save,
                  },
                  child: TextField(
                    key: const ValueKey('remark-text'),
                    controller: _text,
                    // Not disabled while it is sent: the focus would go.
                    readOnly: _busy,
                    autofocus: true,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: StoryRemark.maxLength,
                    buildCounter: nearLimitCounter,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Nur wer am Stück schreibt, liest sie',
                    ),
                  ),
                ),
                if (_error case final error?)
                  Padding(
                    key: _problemKey,
                    padding: const EdgeInsets.only(top: StageSpace.m),
                    child: Semantics(
                      liveRegion: true,
                      child: NoticeBar(
                        error,
                        key: const ValueKey('remark-error'),
                        icon: Icons.error_outline_rounded,
                        tone: NoticeTone.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (widget.delete != null)
              TextButton(
                key: const ValueKey('remark-delete'),
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: _busy ? null : _delete,
                child: const Text('Löschen'),
              ),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
            ValueListenableBuilder(
              valueListenable: _text,
              builder: (context, _, _) => FilledButton(
                key: const ValueKey('remark-save'),
                onPressed: _canSave ? _save : null,
                child: Text(_busy ? 'Wird gespeichert …' : 'Speichern'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
