import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/widgets.dart';
import '../domain/account_roster.dart';
import 'access_actions.dart';
import 'access_widgets.dart';

/// Marks a registration that looks automated, wherever it is listed.
List<Widget> suspicionPills(JsonMap account) => [
  if (withoutBotCheck(account))
    const StatePill(
      'Ohne Botschutz',
      color: StageTheme.amber,
      icon: Icons.shield_outlined,
    ),
  if (caughtByBotTrap(account))
    const StatePill(
      'Verdacht: Bot-Falle',
      color: StageTheme.amber,
      icon: Icons.smart_toy_outlined,
    ),
];

/// A row of "Personen & Zugänge": who it is, what they do in the theater
/// and what they may do in the app. Login details of people are in their
/// editor; accounts without a person have no other page and show them here.
class AccessRow extends StatelessWidget {
  const AccessRow({
    super.key,
    required this.controller,
    required this.entry,
    this.rights = const AccessRights(),
    this.scriptRoles = '',
    this.accessKnown = true,
    this.focused = false,
    this.action,
    this.menu,
    this.onTap,
  });
  final AppController controller;
  final AccessEntry entry;
  final AccessRights rights;

  /// The person's roles in current plays, e.g. "Sommerstück: Graf".
  final String scriptRoles;

  /// Without the account list only the person shows.
  final bool accessKnown;

  /// The row the page was opened for.
  final bool focused;

  /// Below the details, e.g. "Erneut prüfen".
  final Widget? action;
  final Widget? menu;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = entry.account, member = entry.member;
    final status = accessStatus(entry);
    final waiting = status == 'waiting';
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final lines = member == null
        ? const <String>[]
        : [
            [
              controller.roleNames(
                jsonList(member['roleIds']).map((r) => r.toString()),
              ),
              textValue(member['roleName']),
            ].where((s) => s.isNotEmpty).join(' · '),
            scriptRoles,
          ];
    final email = member != null || account == null
        ? null
        : textValue(account['email'], 'Keine E-Mail hinterlegt');
    final login = email == null ? '' : accountLoginLine(account!);
    final pills = <Widget>[
      if (isOwnAccess(controller, entry))
        const StatePill('Du', icon: Icons.person_outline),
      // The block above the list already says that these wait for a person.
      if (accessKnown && !waiting) AccessStatusPill(status),
      if (entry.inactive) const AccessStatusPill('inactive'),
      if (accessKnown && !waiting && entry.unassigned)
        const AccessStatusPill('unassigned'),
      if (account != null && (entry.unassigned || waiting))
        ...suspicionPills(account),
      if (accessKnown) ...RightsPills.of(context, rights),
    ];
    final labels = pills.isEmpty
        ? null
        : Wrap(spacing: 6, runSpacing: 6, children: pills);
    // Large text leaves too little room for them beside the picture.
    final wide = StageText.isLarge(context);
    return SheetRow(
      leading: member == null
          ? const IconBlock(Icons.person_add_alt)
          : ExcludeSemantics(
              child: MemberAvatar(
                controller: controller,
                avatarId: member['avatarId'] as String?,
                initials: textValue(member['initials']),
              ),
            ),
      title: entry.name,
      strong: waiting,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            if (line.isNotEmpty) Text(line, style: note),
          // Only a row without a tap of its own offers its text for copying.
          if (email != null)
            onTap == null
                ? SelectableText(email, style: note)
                : Text(email, style: note),
          if (login.isNotEmpty) Text(login, style: note),
          if (labels != null && !wide)
            Padding(padding: const EdgeInsets.only(top: 6), child: labels),
          if (waiting)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Prüfen & verknüpfen',
                style: StageText.button.copyWith(color: scheme.primary),
              ),
            ),
          ?action,
        ],
      ),
      trailing: menu,
      below: wide ? labels : null,
      onTap: onTap,
      selected: focused,
    );
  }
}
