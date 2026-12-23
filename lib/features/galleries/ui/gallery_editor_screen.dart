import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';

class GalleryEditor extends StatefulWidget {
  const GalleryEditor({super.key, required this.controller, this.gallery});
  final AppController controller;
  final JsonMap? gallery;
  @override
  State<GalleryEditor> createState() => _GalleryEditorState();
}

class _GalleryEditorState extends State<GalleryEditor> {
  late final TextEditingController _title, _description, _url;
  late final _input = Listenable.merge([_title, _description, _url]);
  final _titleFocus = FocusNode();
  String? _production, _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    final g = widget.gallery ?? {};
    _title = TextEditingController(text: textValue(g['title']));
    _description = TextEditingController(text: textValue(g['description']));
    _url = TextEditingController(text: textValue(g['sourceUrl']));
    _production = g['productionId'] as String?;
  }

  /// Nobody else sees a draft, so no album can belong to it.
  Iterable<Production> get _plays =>
      widget.controller.productions.where((p) => !p.scriptDraft);

  /// Any field differs from what was saved.
  bool get _dirty {
    final g = widget.gallery ?? {};
    return !_busy &&
        (_title.text != textValue(g['title']) ||
            _description.text != textValue(g['description']) ||
            _url.text != textValue(g['sourceUrl']) ||
            _production != g['productionId'] as String?);
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _url.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // The route pops before the confirmation shows.
    final messenger = ScaffoldMessenger.of(context);
    final isNew = widget.gallery == null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.remote(
        '/galleries',
        method: 'POST',
        body: {
          ...?widget.gallery,
          'title': _title.text,
          'description': _description.text,
          'sourceUrl': _url.text,
          'productionId': _production,
        },
      );
      if (mounted) {
        Navigator.pop(context, true);
        messenger.showSnackBar(
          SnackBar(
            content: Text(isNew ? 'Album freigegeben.' : 'Album gespeichert.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    title: widget.gallery == null ? 'Album anlegen' : 'Album bearbeiten',
    listenable: _input,
    status: () => EditorStatus(
      dirty: _dirty,
      saving: _busy,
      missing: _title.text.trim().isEmpty
          ? EditorGap('Albumtitel', focus: _titleFocus)
          : null,
      error: _error,
    ),
    saveLabel: widget.gallery == null
        ? 'Für das Ensemble freigeben'
        : 'Album speichern',
    onSave: _save,
    children: (context) => [
      EditorFields(
        children: [
          TextField(
            controller: _title,
            focusNode: _titleFocus,
            enabled: !_busy,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Albumtitel'),
          ),
          TextField(
            controller: _url,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Immich-Freigabelink',
              hintText: 'https://photo.rittmann.cloud/s/…',
              helperText:
                  'Ohne Freigabelink kannst du eigene Bilder hochladen.',
              helperMaxLines: 3,
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: _plays.any((p) => p.id == _production)
                ? _production
                : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Stück'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Ohne Zuordnung')),
              for (final p in _plays)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(p.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) => setState(
                    () => _production = v?.isEmpty == true ? null : v,
                  ),
          ),
          TextField(
            controller: _description,
            enabled: !_busy,
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Beschreibung',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ],
  );
}
