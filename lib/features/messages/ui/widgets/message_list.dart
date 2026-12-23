import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets.dart';
import '../../../polls/ui/widgets/poll_list.dart' show deadlineDay;
import '../../domain/message_selectors.dart';
import '../message_detail_screen.dart';
import 'message_author.dart';

final _shortDay = DateFormat('d. MMM', 'de');
final _whitespace = RegExp(r'\s+');

/// Whole calendar days from [date] to [now], also across a change of the
/// clocks (a day of 23 hours).
int daysAgo(DateTime date, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(date.year, date.month, date.day)).inDays;

/// Where the form of a message stands for the member.
enum MessageForm { none, open, submitted, closed, forOthers }

/// One message as the lists show it. Texts are prepared when a row is first
/// shown and then kept for as long as the data stays the same.
class MessageEntry {
  MessageEntry._(this._controller, this.message, this._now)
    : unread = messageUnreadFor(_controller.user, message),
      forOthers = !messageAddressedTo(_controller.user, message),
      form = _formOf(_controller.user, message),
      date = dateValue(message['createdAt'])?.toLocal();

  static MessageForm _formOf(AppUser? user, JsonMap message) {
    if (readJsonMap(message['form']).isEmpty) return MessageForm.none;
    if (textValue(message['myFormSubmittedAt']).isNotEmpty) {
      return MessageForm.submitted;
    }
    if (message['formClosed'] == true) return MessageForm.closed;
    return messageHasOpenFormFor(user, message)
        ? MessageForm.open
        : MessageForm.forOthers;
  }

  final AppController _controller;
  final DateTime _now;
  final JsonMap message;

  /// Admins also receive messages to others; those stay in the background.
  final bool unread, forOthers;
  final MessageForm form;
  final DateTime? date;

  String get id => textValue(message['id']);
  String get title => textValue(message['title']);

  late final String formTitle = textValue(
    readJsonMap(message['form'])['title'],
    title,
  );

  /// The day on which the form no longer takes answers; from its start on.
  late final DateTime? formClosesAt = switch (dateValue(
    readJsonMap(message['form'])['deleteAfter'],
  )) {
    null => null,
    final day => DateTime(day.year, day.month, day.day),
  };

  /// "bis morgen", "bis Mi. 30. Dez.": the last day to hand in the form.
  late final String formDeadline = switch (formClosesAt) {
    null => '',
    final end =>
      'bis ${deadlineDay(DateTime(end.year, end.month, end.day - 1), _now)}',
  };

  bool get hasLink => textValue(message['link']).isNotEmpty;

  late final TheaterMember? author = _controller.memberById(
    intValue(message['authorId']),
  );

  /// Author and the start of the text on one flowing line: paragraphs and
  /// blank lines would leave the preview with just the salutation.
  late final String preview = [
    textValue(message['authorName']),
    textValue(
      message['body'],
    ).characters.take(240).toString().replaceAll(_whitespace, ' ').trim(),
  ].where((text) => text.isNotEmpty).join(' · ');

  /// Time within the section the message is in: "08:12", "Gestern", "So.",
  /// "14. Dez." or, from another year, "14.12.2025".
  late final String time = switch (date) {
    null => '',
    final date => switch (daysAgo(date, _now)) {
      <= 0 => Fmt.time(date),
      1 => 'Gestern',
      < 7 => '${Fmt.weekday(date)}.',
      _ when date.year == _now.year => _shortDay.format(date),
      _ => Fmt.numericDate.format(date),
    },
  };

  late final String section = switch (date) {
    null => 'Früher',
    final date => switch (daysAgo(date, _now)) {
      <= 0 => 'Heute',
      < 7 => 'Letzte 7 Tage',
      _ => 'Früher',
    },
  };

  /// Admins only: who the message went to and how many have read it.
  late final String reach = [
    if (message['audience'] != 'all')
      _controller.audienceLabel(
        jsonList(message['roleIds']).map((id) => id.toString()),
        jsonList(message['recipientPersonIds']).map(intValue),
        jsonList(message['productionIds']).map((id) => id.toString()),
      ),
    if (jsonList(message['recipientIds']) case final recipients
        when recipients.isNotEmpty)
      'Gelesen ${jsonList(message['readerIds']).length}/${recipients.length}',
  ].join(' · ');
}

/// Consecutive messages below one heading.
typedef MessageSection = ({String title, List<MessageEntry> entries});

/// All messages with their counts, derived once per data state and day.
class MessageDigest {
  MessageDigest._(this._user, this.entries, this._version, this._day)
    : unread = entries.where((e) => e.unread).length;

  factory MessageDigest.of(AppController controller) {
    final now = controller.now.toLocal(), day = DateUtils.dateOnly(now);
    final known = _digests[controller];
    if (known != null &&
        known._version == controller.dataVersion &&
        known._day == day &&
        identical(known._user, controller.user)) {
      return known;
    }
    return _digests[controller] = MessageDigest._(
      controller.user,
      [for (final m in controller.messages) MessageEntry._(controller, m, now)],
      controller.dataVersion,
      day,
    );
  }

  static final _digests = Expando<MessageDigest>('messageDigest');

  final AppUser? _user;
  final int _version;
  final DateTime _day;
  final List<MessageEntry> entries;
  final int unread;

  bool get admin => _user?.isAdmin == true;

  late final List<MessageSection> all = _sections(entries);
  late final List<MessageSection> unreadOnly = _sections(
    entries.where((e) => e.unread),
  );

  /// Forms to hand in, those behind the member, and forms for others that
  /// only admins see.
  late final List<MessageEntry> formsOpen = [
    for (final entry in entries)
      if (entry.form == MessageForm.open) entry,
  ];
  late final List<MessageEntry> formsDone = [
    for (final entry in entries)
      if (entry.form == MessageForm.submitted ||
          entry.form == MessageForm.closed && !entry.forOthers)
        entry,
  ];
  late final List<MessageEntry> formsForOthers = [
    for (final entry in entries)
      if (entry.form == MessageForm.forOthers ||
          entry.form == MessageForm.closed && entry.forOthers)
        entry,
  ];

  static List<MessageSection> _sections(Iterable<MessageEntry> entries) {
    final sections = <MessageSection>[];
    for (final entry in entries) {
      if (sections.isEmpty || sections.last.title != entry.section) {
        sections.add((title: entry.section, entries: []));
      }
      sections.last.entries.add(entry);
    }
    return sections;
  }
}

/// One message in a list: who, what, when, and whether it is new.
class MessageRow extends StatelessWidget {
  const MessageRow({
    super.key,
    required this.controller,
    required this.entry,
    this.admin = false,
  });
  final AppController controller;
  final MessageEntry entry;

  /// Adds the audience and how many have read it.
  final bool admin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final muted = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final (form, formColor) = switch (entry.form) {
      MessageForm.none => (null, null),
      MessageForm.open => ('Formular offen', scheme.primary),
      MessageForm.submitted => (
        'Formular abgegeben',
        StageTheme.accentText(StageTheme.green, theme.brightness),
      ),
      MessageForm.closed => ('Formular geschlossen', scheme.onSurfaceVariant),
      MessageForm.forOthers => ('Mit Formular', scheme.onSurfaceVariant),
    };
    final facts = <Widget>[
      if (form != null)
        _Fact(form, icon: Icons.description_outlined, color: formColor),
      if (entry.hasLink) const _Fact('Mit Link', icon: Icons.link),
      if (entry.forOthers) const _Fact('Nicht an dich'),
      if (admin && entry.reach.isNotEmpty)
        _Fact(entry.reach, icon: Icons.visibility_outlined),
    ];
    return SheetRow(
      leading: MessageAuthor(
        controller: controller,
        author: entry.author,
        unread: entry.unread,
      ),
      title: entry.title,
      strong: entry.unread,
      titleStyle: entry.forOthers
          ? TextStyle(color: scheme.onSurfaceVariant)
          : null,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.xs),
              child: Wrap(
                spacing: StageSpace.m,
                runSpacing: 2,
                children: facts,
              ),
            ),
        ],
      ),
      trailing: Text(
        entry.time,
        style: StageText.note.copyWith(
          color: entry.unread ? scheme.primary : scheme.onSurfaceVariant,
          fontWeight: entry.unread ? FontWeight.w700 : null,
        ),
      ),
      stackTrailing: true,
      onTap: () => openPage(
        context,
        MessageDetailScreen(controller: controller, message: entry.message),
      ),
    );
  }
}

/// A small remark below a row's text.
class _Fact extends StatelessWidget {
  const _Fact(this.label, {this.icon, this.color});
  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: StageSpace.xs),
        ],
        Flexible(
          child: Text(label, style: StageText.small.copyWith(color: color)),
        ),
      ],
    );
  }
}
