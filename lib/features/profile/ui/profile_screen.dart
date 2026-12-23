import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../me/ui/widgets/page_list.dart';
import '../../settings/ui/widgets/switch_row.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late String? _avatar;
  late int _version;
  Uint8List? _selected;
  String? _uploadedAvatar;
  bool _busy = false, _hasDraft = false, _conflict = false;
  String? _error;

  /// "Über mich" and hiding the website data; only on servers that know them.
  late final bool _details = widget.controller.supports('ensembleProfiles');
  final _about = TextEditingController();
  final _scroll = ScrollController();
  String _savedAbout = '';
  bool _hidden = false, _savedHidden = false;

  /// Whether the page was last built with changed details.
  bool _shownDirty = false;

  @override
  void initState() {
    super.initState();
    final u = widget.controller.user!;
    _avatar = u.avatarId;
    _version = u.profileVersion;
    _loadDetails();
    // Typing only matters to the page when it starts or ends a draft.
    _about.addListener(() {
      if (_detailsDirty != _shownDirty) setState(() {});
    });
  }

  @override
  void dispose() {
    _about.dispose();
    _scroll.dispose();
    super.dispose();
  }

  TheaterMember? get _member {
    final personId = widget.controller.user?.personId;
    return widget.controller.members.where((m) => m.id == personId).firstOrNull;
  }

  void _loadDetails() {
    final member = _member;
    _savedAbout = member?.about ?? '';
    _savedHidden = _hidden = member?.websiteHidden ?? false;
    _about.text = _savedAbout;
  }

  bool get _detailsDirty =>
      _details &&
      (_about.text.trim() != _savedAbout.trim() || _hidden != _savedHidden);

  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (file == null) return;
      if (await file.length() > 8 * 1024 * 1024) {
        throw const ApiException('Bitte ein Bild bis 8 MB auswählen.');
      }
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _selected = bytes;
          _uploadedAvatar = null;
          _hasDraft = true;
          _error = null;
        });
      }
    } catch (e) {
      _fail(
        e is ApiException
            ? e.message
            : 'Das Bild konnte nicht ausgewählt werden.',
      );
    }
  }

  /// Shows [message] above the fields, scrolled into view.
  void _fail(String message, {bool? conflict}) {
    if (!mounted) return;
    setState(() {
      _conflict = conflict ?? _conflict;
      _error = message;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _save() async {
    if (_busy) return;
    // Nothing changed: leave without a round trip to the server.
    if (!_hasDraft && !_detailsDirty) {
      Navigator.pop(context);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final removed = _selected == null && _avatar == null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_selected != null && _uploadedAvatar == null) {
        final upload = await widget.controller.remote(
          '/media',
          method: 'POST',
          body: {'kind': 'profile', 'content': base64Encode(_selected!)},
        );
        _uploadedAvatar = textValue(upload['id']);
      }
      final details = _detailsDirty, picture = _hasDraft;
      await widget.controller.saveProfile(
        avatarId: _selected != null ? _uploadedAvatar : _avatar,
        version: _version,
        about: _details ? _about.text.trim() : null,
        websiteHidden: _details ? _hidden : null,
      );
      if (!mounted) return;
      setState(() {
        _hasDraft = false;
        _savedAbout = _about.text.trim();
        _savedHidden = _hidden;
      });
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            details || !picture
                ? 'Profil gespeichert.'
                : removed
                ? 'Profilbild entfernt.'
                : 'Profilbild gespeichert.',
          ),
        ),
      );
    } catch (e) {
      final conflict = e is ApiException && e.statusCode == 409;
      _fail(
        conflict
            ? 'Dein Profil wurde inzwischen geändert. Lade den aktuellen '
                  'Stand, bevor du erneut speicherst. Dein ${_hasDraft ? 'Bildentwurf' : 'Entwurf'} bleibt erhalten.'
            : userMessage(e),
        conflict: conflict,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    setState(() => _busy = true);
    try {
      await widget.controller.refresh();
      if (!mounted) return;
      final user = widget.controller.user;
      if (widget.controller.error != null || user == null) {
        throw ApiException(
          widget.controller.error ?? 'Das Profil konnte nicht geladen werden.',
        );
      }
      setState(() {
        _version = user.profileVersion;
        if (!_hasDraft) _avatar = user.avatarId;
        if (!_detailsDirty) _loadDetails();
        _conflict = false;
        _error = null;
      });
    } catch (e) {
      _fail(userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _shownDirty = _detailsDirty;
    return DiscardGuard(
      dirty: (_hasDraft || _shownDirty) && !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Mein Profil')),
        body: Column(
          children: [
            Expanded(
              child: PageList(controller: _scroll, children: _fields(context)),
            ),
            _bar(),
          ],
        ),
      ),
    );
  }

  List<Widget> _fields(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = widget.controller;
    final user = controller.user;
    final locked = _busy || controller.isDemo;
    return [
      if (_error != null) ...[
        NoticeBar(
          _error!,
          icon: Icons.error_outline,
          tone: NoticeTone.error,
          actionLabel: _conflict
              ? _busy
                    ? 'Wird geladen …'
                    : 'Aktuellen Stand laden'
              : null,
          onAction: _busy ? null : _reload,
        ),
        const SizedBox(height: StageSpace.l),
      ],
      Center(child: _picture(context)),
      const SizedBox(height: StageSpace.m),
      Text(
        user?.name ?? '',
        textAlign: TextAlign.center,
        style: StageText.detail.copyWith(color: scheme.onSurface),
      ),
      if (user?.roleIds.isNotEmpty == true)
        Text(
          controller.roleNames(user!.roleIds),
          textAlign: TextAlign.center,
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: StageSpace.s,
        children: [
          TextButton.icon(
            onPressed: locked ? null : _pick,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Bild auswählen'),
          ),
          if (_selected != null || _avatar != null)
            TextButton(
              onPressed: locked
                  ? null
                  : () => setState(() {
                      _selected = null;
                      _uploadedAvatar = null;
                      _avatar = null;
                      _hasDraft = true;
                    }),
              child: const Text('Entfernen'),
            ),
        ],
      ),
      if (controller.isDemo)
        const NoticeBar(
          'Profilbilder benötigen ein verbundenes Theaterkonto.',
          icon: Icons.info_outline,
          tone: NoticeTone.neutral,
        ),
      if (_details) ...[
        const SizedBox(height: StageSpace.l),
        TextField(
          key: const ValueKey('profile-about'),
          controller: _about,
          enabled: !locked,
          minLines: 3,
          maxLines: 8,
          maxLength: aboutMaxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Über mich',
            hintText: 'Ein paar Sätze für dein Profil im Ensemble',
            helperText:
                'Sehen alle freigegebenen Mitglieder. Leer lassen, '
                'wenn du keinen Text zeigen möchtest.',
            helperMaxLines: 3,
            alignLabelWithHint: true,
          ),
        ),
      ],
      const SizedBox(height: StageSpace.l),
      RowSheet(
        children: [
          if (_details)
            SwitchRow(
              tileKey: const ValueKey('profile-website-visible'),
              icon: Icons.public,
              title: 'Angaben der Website zeigen',
              subtitle:
                  'Rollen und Aufgaben von kolpingtheater-ramsen.de auf deinem '
                  'Profil in der App. Die Website selbst ändert sich dadurch nicht.',
              value: !_hidden,
              onChanged: locked
                  ? null
                  : (value) => setState(() => _hidden = !value),
              first: true,
            ),
          const SheetRow(
            icon: Icons.badge_outlined,
            title: 'Name und Rollen pflegt die Theaterleitung.',
            subtitle:
                'Wenn hier etwas nicht stimmt, sag der Theaterleitung Bescheid.',
          ),
        ],
      ),
    ];
  }

  Widget _picture(BuildContext context) => switch (_selected) {
    final bytes? => ClipOval(
      child: Image.memory(
        bytes,
        width: _pictureSize,
        height: _pictureSize,
        fit: BoxFit.cover,
        // The picked file is far larger than the circle.
        cacheWidth:
            (_pictureSize * 1.5 * MediaQuery.devicePixelRatioOf(context))
                .round(),
      ),
    ),
    null => MemberAvatar(
      controller: widget.controller,
      avatarId: _avatar,
      initials: widget.controller.user?.initials ?? '',
      radius: _pictureSize / 2,
    ),
  };

  Widget _bar() => BottomActionBar(
    // Never disabled without a draft: saving then simply closes the page.
    action: FilledButton(
      onPressed: _busy || _conflict ? null : _save,
      child: Text(
        _busy
            ? _conflict
                  ? 'Profil wird geladen …'
                  : 'Wird gespeichert …'
            : 'Speichern',
      ),
    ),
  );

  static const double _pictureSize = 96;
}

/// Longest "Über mich" text; the server allows the same.
const aboutMaxLength = 600;
