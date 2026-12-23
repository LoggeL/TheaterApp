import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets.dart';
import '../../../forms/ui/form_response_screen.dart';
import '../../../polls/ui/poll_detail_screen.dart';
import '../../../polls/ui/widgets/poll_list.dart';
import '../../../slots/ui/slot_pool_screen.dart';
import '../message_detail_screen.dart';
import 'message_list.dart';
import 'post_digest.dart';

/// Opens the form of a message; what was handed in shows at once after it.
Future<void> openPostForm(
  BuildContext context,
  AppController controller,
  MessageEntry entry,
) async {
  await openPage(
    context,
    FormResponseScreen(controller: controller, messageId: entry.id),
  );
  if (context.mounted) await refreshWithFeedback(context, controller);
}

/// Something to answer: what it is, until when, and the way straight to it.
class PostTaskRow extends StatelessWidget {
  const PostTaskRow({super.key, required this.controller, required this.task});
  final AppController controller;
  final PostTask task;

  @override
  Widget build(BuildContext context) => SheetRow(
    icon: switch (task.entry) {
      MessageEntry() => Icons.description_outlined,
      PollEntry() => Icons.how_to_vote_outlined,
      _ => Icons.event_available_outlined,
    },
    title: task.title,
    strong: true,
    subtitle: task.info,
    onTap: () => switch (task.entry) {
      final MessageEntry form => openPostForm(context, controller, form),
      final PollEntry poll => openPage<void>(
        context,
        PollDetailScreen(controller: controller, pollId: poll.poll.id),
      ),
      final SlotEntry slot => openPage<void>(
        context,
        SlotPoolScreen(controller: controller, poolId: slot.pool.id),
      ),
      _ => null,
    },
  );
}

/// Two quiet lines below a row's title, the second one with the state.
class _Details extends StatelessWidget {
  const _Details(this.first, this.state, {this.color});
  final String first, state;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (first.isNotEmpty)
          Text(first, style: StageText.note.copyWith(color: muted)),
        Text(state, style: StageText.small.copyWith(color: color ?? muted)),
      ],
    );
  }
}

/// A form in the list of forms, with the message it came with.
class FormRow extends StatelessWidget {
  const FormRow({super.key, required this.controller, required this.entry});
  final AppController controller;
  final MessageEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final green = StageTheme.accentText(StageTheme.green, theme.brightness);
    final others = entry.forOthers && entry.form != MessageForm.submitted;
    final (icon, state, color) = switch (entry.form) {
      _ when others => (
        Icons.description_outlined,
        'Nicht an dich',
        scheme.onSurfaceVariant,
      ),
      MessageForm.open => (
        Icons.description_outlined,
        entry.formDeadline.isEmpty
            ? 'Noch nicht abgegeben'
            : 'Noch nicht abgegeben · ${entry.formDeadline}',
        scheme.primary,
      ),
      MessageForm.submitted => (Icons.task_alt, 'Abgegeben', green),
      _ => (Icons.lock_outline, 'Geschlossen', scheme.onSurfaceVariant),
    };
    return SheetRow(
      icon: icon,
      iconColor: color,
      title: entry.formTitle,
      strong: entry.form == MessageForm.open,
      subtitleWidget: _Details(
        entry.formTitle == entry.title ? '' : entry.title,
        state,
        color: color,
      ),
      // Admins find the answers to a form for others at its message.
      onTap: () => others
          ? openPage<void>(
              context,
              MessageDetailScreen(
                controller: controller,
                message: entry.message,
              ),
            )
          : openPostForm(context, controller, entry),
    );
  }
}

/// A Terminfinder in the list of those the member is invited to.
class SlotRow extends StatelessWidget {
  const SlotRow({super.key, required this.controller, required this.entry});
  final AppController controller;
  final SlotEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final waiting = entry.state == SlotState.waiting;
    final color = switch (entry.state) {
      SlotState.waiting => scheme.primary,
      SlotState.booked => StageTheme.accentText(
        StageTheme.green,
        theme.brightness,
      ),
      _ => scheme.onSurfaceVariant,
    };
    return SheetRow(
      icon: Icons.event_available_outlined,
      iconColor: color,
      title: entry.pool.title,
      strong: waiting,
      subtitleWidget: waiting
          ? _Details(entry.info, 'Zeit wählen', color: color)
          : _Details('', entry.info, color: color),
      onTap: () => openPage(
        context,
        SlotPoolScreen(controller: controller, poolId: entry.pool.id),
      ),
    );
  }
}
