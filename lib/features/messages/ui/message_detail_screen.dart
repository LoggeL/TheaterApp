import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/nudges.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../forms/ui/form_response_screen.dart';
import '../../forms/ui/form_submissions_screen.dart';
import '../domain/message_selectors.dart';
import 'widgets/message_audience.dart';
import 'widgets/message_author.dart';

class MessageTargetScreen extends StatefulWidget {
  const MessageTargetScreen({
    super.key,
    required this.controller,
    required this.messageId,
  });
  final AppController controller;
  final String messageId;
  @override
  State<MessageTargetScreen> createState() => _MessageTargetScreenState();
}

class _MessageTargetScreenState extends State<MessageTargetScreen> {
  late Future<void> _loading = Future.microtask(widget.controller.refresh);

  void _retry() {
    setState(() {
      _loading = widget.controller.refresh();
    });
  }

  // Listens to the controller so a message that arrives with a later sync
  // still replaces the placeholder.
  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        final c = widget.controller;
        final message = c.messages
            .where((m) => m['id'] == widget.messageId)
            .firstOrNull;
        if (message != null) {
          return MessageDetailScreen(controller: c, message: message);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Mitteilung')),
          body: SingleChildScrollView(
            padding: pagePadding(context, top: StageSpace.s),
            child: snapshot.connectionState != ConnectionState.done
                ? const LoadingRows(count: 3)
                // Offline nobody can tell whether the message is gone or
                // just newer than the stored data.
                : c.isOffline
                ? LoadError(
                    title: 'Mitteilung noch nicht geladen',
                    message:
                        'Du bist offline. Mit Verbindung lässt sich die Mitteilung öffnen.',
                    onRetry: _retry,
                  )
                : const EmptyState(
                    icon: Icons.mail_outline,
                    title: 'Mitteilung nicht verfügbar',
                    message:
                        'Die Mitteilung wurde entfernt oder ist für dein Konto nicht freigegeben.',
                  ),
          ),
        );
      },
    ),
  );
}

/// Messages already reminded about, per controller and thus per app session,
/// so nobody gets the same reminder twice. Only used for older servers;
/// servers with `nudges` report `lastRemindedAt` and enforce a cooldown.
final _reminded = Expando<Set<String>>('reminded messages');

class MessageDetailScreen extends StatefulWidget {
  const MessageDetailScreen({
    super.key,
    required this.controller,
    required this.message,
  });
  final AppController controller;
  final JsonMap message;
  @override
  State<MessageDetailScreen> createState() => _MessageDetailScreenState();
}

class _MessageDetailScreenState extends State<MessageDetailScreen> {
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    // Marked as read once the page is in place: the receipt updates the
    // whole app, which would otherwise stutter the page transition.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await routeTransitionDone(context);
      if (widget.message['read'] != true) {
        widget.controller
            .performAction({
              'action': 'message.read',
              'id': widget.message['id'],
            })
            .then<void>(
              (_) {},
              onError: (Object e) {
                if (mounted) showProblem(context, e);
              },
            );
      }
    });
  }

  /// The latest version from the snapshot, e.g. with fresh read receipts.
  JsonMap get _message =>
      widget.controller.messages
          .where((m) => m['id'] == widget.message['id'])
          .firstOrNull ??
      widget.message;

  Set<String> get _remindedHere => _reminded[widget.controller] ??= <String>{};

  Future<void> _remind(int open, List<String> names) async {
    final people = open == 1 ? '1 Person' : '$open Personen';
    final confirmed = await confirmAction(
      context,
      title: '$people per Push erinnern?',
      message: names.isEmpty
          ? 'Alle, die die Mitteilung noch nicht gelesen haben, erhalten einen Push.'
          : 'Noch nicht gelesen ${names.length == 1 ? 'hat' : 'haben'}: ${names.join(', ')}.',
      confirmLabel: 'Erinnern',
      scrollable: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await widget.controller.performActionWithResult({
        'action': 'message.remind',
        'id': widget.message['id'],
      });
      _remindedHere.add(textValue(widget.message['id']));
      if (mounted) {
        final count = result.data?['recipients'];
        final reached = count is num
            ? count == 1
                  ? '1 Person'
                  : '${count.toInt()} Personen'
            : people;
        showDone(
          context,
          outcomeText(
            result.outcome,
            done: 'Erinnerung an $reached gesendet.',
            queued: 'Erinnerung an $people vorgemerkt.',
          ),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Mitteilung löschen?',
      message:
          'Die Mitteilung verschwindet für alle Empfänger. Das lässt sich nicht rückgängig machen.',
      confirmLabel: 'Löschen',
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.controller.performAction({
        'action': 'message.delete',
        'id': widget.message['id'],
      });
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Mitteilung gelöscht.')));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller, m = _message, theme = Theme.of(context);
      final admin = c.user?.isAdmin == true;
      final date = dateValue(m['createdAt'])?.toLocal();
      final author = c.memberById(intValue(m['authorId']));
      return Scaffold(
        appBar: AppBar(
          title: const Text('Mitteilung'),
          actions: [
            if (admin)
              IconButton(
                tooltip: 'Mitteilung löschen',
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: ListView(
          padding: pagePadding(context, top: StageSpace.s),
          children: [
            WholeText(
              textValue(m['title']),
              style: theme.textTheme.headlineMedium!,
            ),
            const SizedBox(height: StageSpace.l),
            Row(
              children: [
                MessageAuthor(controller: c, author: author),
                const SizedBox(width: StageSpace.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(textValue(m['authorName']), style: StageText.button),
                      if (date != null)
                        Text(
                          '${Fmt.weekdayDateYear.format(date)} · ${Fmt.time(date)}',
                          style: StageText.note.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (m['audience'] != 'all') ...[
              const SizedBox(height: StageSpace.m),
              messageAudience(c, m),
            ],
            const SizedBox(height: StageSpace.xl),
            LinkedText(textValue(m['body']), style: theme.textTheme.bodyLarge),
            if (textValue(m['link']).isNotEmpty) ...[
              const SizedBox(height: StageSpace.xl),
              _MessageLink(
                link: textValue(m['link']),
                label: textValue(m['linkLabel']),
              ),
            ],
            if (readJsonMap(m['form']).isNotEmpty)
              _AttachedForm(controller: c, message: m),
            if (admin && jsonList(m['recipientIds']).isNotEmpty)
              _ReadStatus(
                controller: c,
                message: m,
                busy: _busy,
                reminded: c.supports('nudges')
                    ? remindCoolingDown(
                        dateValue(m['lastRemindedAt'])?.toLocal(),
                        c.now,
                      )
                    : _remindedHere.contains(textValue(m['id'])),
                onRemind: _remind,
              ),
          ],
        ),
      );
    },
  );
}

/// The form a message asks for: its state in one sentence and the way in.
class _AttachedForm extends StatelessWidget {
  const _AttachedForm({required this.controller, required this.message});

  final AppController controller;
  final JsonMap message;

  Future<void> _open(BuildContext context) async {
    await openPage(
      context,
      FormResponseScreen(
        controller: controller,
        messageId: textValue(message['id']),
      ),
    );
    if (context.mounted) await refreshWithFeedback(context, controller);
  }

  @override
  Widget build(BuildContext context) {
    final form = readJsonMap(message['form']);
    final submitted = textValue(message['myFormSubmittedAt']).isNotEmpty;
    final closed = message['formClosed'] == true;
    final addressed = messageAddressedTo(controller.user, message);
    final brightness = Theme.of(context).brightness;
    final open = !closed && !submitted && addressed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Formular'),
        RowSheet(
          children: [
            SheetRow(
              icon: submitted ? Icons.task_alt : Icons.description_outlined,
              iconColor: submitted
                  ? StageTheme.accentText(StageTheme.green, brightness)
                  : null,
              title: textValue(form['title']),
              titleMaxLines: null,
              strong: open,
              subtitle: closed
                  ? 'Dieses Formular ist geschlossen. Die Aufbewahrungsfrist ist abgelaufen.'
                  : submitted
                  ? 'Deine Angaben wurden abgegeben. Du kannst die Bestätigung ansehen und als PDF speichern.'
                  : addressed
                  ? 'Direkt in der App ausfüllen und abgeben. Eine PDF-Kopie kannst du jederzeit exportieren.'
                  : 'Dieses Formular ist an die Empfänger der Mitteilung gerichtet.',
              below: Align(
                alignment: AlignmentDirectional.centerStart,
                child: open
                    ? FilledButton.icon(
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Formular ausfüllen'),
                        onPressed: () => _open(context),
                      )
                    : FilledButton.tonalIcon(
                        icon: Icon(
                          submitted
                              ? Icons.receipt_long_outlined
                              : Icons.visibility_outlined,
                        ),
                        label: Text(
                          submitted && !closed
                              ? 'Meine Abgabe'
                              : 'Formular ansehen',
                        ),
                        onPressed: () => _open(context),
                      ),
              ),
            ),
            if (controller.user?.isAdmin == true)
              SheetRow(
                icon: Icons.fact_check_outlined,
                title: 'Abgaben (${intValue(message['formSubmissionCount'])})',
                onTap: () => openPage(
                  context,
                  FormSubmissionsScreen(
                    controller: controller,
                    messageId: textValue(message['id']),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Opens the message's web link outside the app.
class _MessageLink extends StatelessWidget {
  const _MessageLink({required this.link, required this.label});
  final String link, label;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(link);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.tonalIcon(
          onPressed: uri == null ? null : () => openWebLink(context, uri),
          icon: const Icon(Icons.open_in_new),
          label: Text(label.isEmpty ? 'Link öffnen' : label),
        ),
        const SizedBox(height: StageSpace.xs),
        SelectableText(
          uri?.host.isNotEmpty == true ? uri!.host : link,
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ReadStatus extends StatelessWidget {
  const _ReadStatus({
    required this.controller,
    required this.message,
    required this.busy,
    required this.reminded,
    required this.onRemind,
  });
  final AppController controller;
  final JsonMap message;
  final bool busy;

  /// Just reminded (within the server's cooldown, or in this session on
  /// older servers); the button stays disabled.
  final bool reminded;
  final void Function(int open, List<String> names) onRemind;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final recipients = jsonList(message['recipientIds']).map(intValue).toSet();
    final readers = jsonList(message['readerIds']).map(intValue).toSet();
    final unreadNames = <String>[], readNames = <String>[];
    for (final m in controller.members) {
      if (!recipients.contains(m.id)) continue;
      (readers.contains(m.id) ? readNames : unreadNames).add(m.name);
    }
    final open = recipients.length - readers.length;
    final last = dateValue(message['lastRemindedAt']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Lesestatus'),
        RowSheet(
          leading: false,
          children: [
            Padding(
              padding: const EdgeInsets.all(StageSpace.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${readers.length} von ${recipients.length} gelesen',
                    style: StageText.button.copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(height: StageSpace.s),
                  ShareBar(
                    recipients.isEmpty ? 0 : readers.length / recipients.length,
                  ),
                  if (open > 0 && controller.pushConfigured) ...[
                    const SizedBox(height: StageSpace.m),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.tonalIcon(
                        onPressed: busy || reminded
                            ? null
                            : () => onRemind(open, unreadNames),
                        icon: Icon(
                          reminded
                              ? Icons.check
                              : Icons.notifications_active_outlined,
                        ),
                        label: Text(
                          reminded
                              ? 'Erinnerung gesendet'
                              : open == 1
                              ? '1 Person per Push erinnern'
                              : '$open Personen per Push erinnern',
                        ),
                      ),
                    ),
                  ],
                  if (last != null) ...[
                    const SizedBox(height: StageSpace.s),
                    Text(
                      lastRemindedLabel(
                        last,
                        intValue(message['remindCount']),
                        controller.now,
                      ),
                      style: note,
                    ),
                  ],
                ],
              ),
            ),
            if (open > 0)
              _Names('Noch nicht gelesen', unreadNames, initiallyOpen: true),
            if (readers.isNotEmpty) _Names('Gelesen', readNames),
          ],
        ),
      ],
    );
  }
}

/// People below a heading that folds them away.
class _Names extends StatefulWidget {
  const _Names(this.title, this.names, {this.initiallyOpen = false});
  final String title;
  final List<String> names;
  final bool initiallyOpen;

  @override
  State<_Names> createState() => _NamesState();
}

class _NamesState extends State<_Names> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetRow(
        title: '${widget.title} (${widget.names.length})',
        expanded: _open,
        trailing: Icon(
          _open ? Icons.expand_less : Icons.expand_more,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onTap: () => setState(() => _open = !_open),
      ),
      if (_open && widget.names.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            0,
            StageSpace.l,
            StageSpace.m,
          ),
          child: Wrap(
            spacing: StageSpace.s,
            runSpacing: FilterChips.runSpacing(context),
            children: [
              for (final name in widget.names)
                Chip(label: Text(name), visualDensity: VisualDensity.compact),
            ],
          ),
        ),
    ],
  );
}
