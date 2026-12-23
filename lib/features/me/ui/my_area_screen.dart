import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../app/platform/pwa_install.dart';
import '../../../app/platform/pwa_install_card.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/app_version.dart';
import '../../../core/device_services.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../absences/ui/absences_screen.dart';
import '../../auth/ui/account_providers_screen.dart';
import '../../auth/ui/password_screen.dart';
import '../../changelog/changelog.dart';
import '../../ensemble/ui/members_screen.dart';
import '../../feedback/feedback.dart';
import '../../galleries/ui/gallery_list_screen.dart';
import '../../games/games.dart';
import '../../participation/ui/participation_screen.dart';
import '../../profile/ui/profile_screen.dart';
import '../../settings/ui/privacy_page.dart';
import '../../settings/ui/settings_screen.dart';
import '../../sync/ui/sync_screen.dart';
import '../domain/absence_summary.dart';
import 'widgets/logout_button.dart';

class MyAreaScreen extends StatefulWidget {
  const MyAreaScreen({
    super.key,
    required this.controller,
    required this.devices,
    this.installation,
  });
  final AppController controller;
  final DeviceServices devices;

  /// Web installation state; created on demand when omitted.
  final PwaInstallation? installation;
  @override
  State<MyAreaScreen> createState() => _MyAreaScreenState();
}

class _MyAreaScreenState extends State<MyAreaScreen> {
  late final PwaInstallation _installation;
  late Listenable _updates;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _installation = widget.installation ?? PwaInstallation.create();
    _updates = Listenable.merge([_installation, widget.controller]);
  }

  @override
  void didUpdateWidget(MyAreaScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _updates = Listenable.merge([_installation, widget.controller]);
    }
  }

  @override
  void dispose() {
    if (widget.installation == null) _installation.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    if (_installation.canPrompt) {
      try {
        await _installation.prompt();
      } catch (_) {
        if (mounted) {
          showDone(
            context,
            'Die Installation konnte nicht gestartet werden. Bitte nutze das Browsermenü.',
          );
        }
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _installation.devicePlatform == 'ios'
          ? IosInstallSteps(embedded: _installation.embedded)
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: PwaInstallCard(installation: _installation),
              ),
            ),
    );
  }

  /// The one place for version, news, privacy and licences.
  void _about() => showAboutDialog(
    context: context,
    applicationName: Brand.name,
    applicationVersion: appVersionLabel,
    // Seven quick taps on the logo open a small game for the ensemble.
    applicationIcon: Builder(
      builder: (dialog) => SecretTap(
        onUnlocked: () {
          Navigator.pop(dialog);
          openStageRunner(context, controller);
        },
        child: const BrandLogo(size: 41),
      ),
    ),
    children: [
      const Text(
        'Termine, Rückmeldungen, Drehbücher und Mitteilungen des Ensembles an einem Ort. Bei Fragen zur App hilft dir die Theaterleitung weiter.',
      ),
      const SizedBox(height: StageSpace.s),
      Builder(
        builder: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              onPressed: () {
                Navigator.pop(dialog);
                openChangelog(context, controller: controller);
              },
              icon: const Icon(Icons.history),
              label: Wrap(
                spacing: StageSpace.s,
                runSpacing: StageSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Was ist neu?'),
                  if (hasUnseenChangelog(controller)) const StatePill('Neu'),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: () => openPrivacyPage(dialog),
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('Datenschutz'),
            ),
          ],
        ),
      ),
    ],
  );

  /// Where „Ich“ leads; the settings-like rows follow the controller
  /// and the web installation.
  List<TileGroup> _groups(BuildContext context) {
    final active = controller.members.where((m) => m.active).length;
    final showPassword =
        !controller.isDemo &&
        (!controller.usesFirebase ||
            controller.identity?.linkedProviders.contains('password') == true);
    return [
      TileGroup(
        title: 'Für mich',
        tiles: [
          GroupTile(
            icon: Icons.beach_access_outlined,
            title: 'Abwesenheiten',
            subtitle: absenceSummary(controller.absences, controller.now),
            onTap: () =>
                openPage(context, AbsencesScreen(controller: controller)),
          ),
          if (!controller.isDemo)
            GroupTile(
              icon: Icons.event_available_outlined,
              title: 'Meine Teilnahme',
              subtitle: 'Rückmeldungen und Anwesenheit',
              onTap: () => openPage(
                context,
                ParticipationScreen(controller: controller),
              ),
            ),
        ],
      ),
      TileGroup(
        title: 'Ensemble',
        tiles: [
          GroupTile(
            icon: Icons.groups_outlined,
            title: 'Unser Ensemble',
            subtitle: active == 1
                ? '1 aktives Mitglied'
                : '$active aktive Mitglieder',
            onTap: () =>
                openPage(context, MembersScreen(controller: controller)),
          ),
          GroupTile(
            icon: Icons.photo_library_outlined,
            title: 'Galerien',
            subtitle: 'Unsere Stücke in Bildern',
            onTap: () =>
                openPage(context, GalleryListScreen(controller: controller)),
          ),
        ],
      ),
      TileGroup(
        title: 'App',
        tiles: [
          GroupTile(
            icon: Icons.settings_outlined,
            title: 'Einstellungen',
            subtitle: 'Benachrichtigungen und Darstellung',
            onTap: () => openPage(
              context,
              SettingsScreen(controller: controller, devices: widget.devices),
            ),
          ),
          GroupTile(
            icon: Icons.sync_outlined,
            title: 'Synchronisierung',
            subtitle: controller.isDemo
                ? 'Demo · alles bleibt auf diesem Gerät'
                : controller.isOffline
                ? 'Offline'
                : remainingChanges(
                        controller.pendingCount,
                        controller.failedCount,
                      ) ??
                      'Alles übertragen',
            subtitleColor: controller.failedCount > 0
                ? Theme.of(context).colorScheme.error
                : null,
            onTap: () => openPage(context, SyncScreen(controller: controller)),
          ),
          if (showPassword)
            GroupTile(
              icon: Icons.lock_outline,
              title: 'Passwort ändern',
              onTap: () =>
                  openPage(context, PasswordScreen(controller: controller)),
            ),
          if (controller.usesFirebase)
            GroupTile(
              icon: Icons.login_outlined,
              title: 'Anmeldearten',
              subtitle: 'Zugänge zu deinem Konto',
              onTap: () => openPage(
                context,
                AccountProvidersScreen(controller: controller),
              ),
            ),
          GroupTile(
            icon: Icons.person_remove_outlined,
            title: 'Konto und Daten löschen',
            onTap: () => openPrivacyPage(context, deletion: true),
          ),
          if (_installation.available && !_installation.installed)
            GroupTile(
              icon: Icons.install_mobile_outlined,
              title: 'App installieren',
              subtitle: 'Direkt über ein Symbol auf deinem Gerät',
              onTap: _install,
            ),
          if (feedbackAvailable(controller))
            GroupTile(
              icon: Icons.feedback_outlined,
              title: 'Feedback geben',
              subtitle: 'Idee, Fehler oder Anregung zur App',
              onTap: () =>
                  openPage(context, FeedbackFormScreen(controller: controller)),
            ),
          GroupTile(
            icon: Icons.info_outline,
            title: 'Über die App',
            subtitle: 'Version, Neuigkeiten, Datenschutz',
            trailing: hasUnseenChangelog(controller)
                ? const StatePill('Neu', key: ValueKey('changelog-new-badge'))
                : null,
            onTap: _about,
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = StageSpace.pageForWidth(constraints.maxWidth);
      return RefreshIndicator(
        onRefresh: () => refreshWithFeedback(context, controller),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xl),
          children: [
            const StageHeader('Ich.'),
            // Phones have no room for the game in the navigation bar: those
            // who play it often find it here. Wide screens show it in the
            // rail.
            if (gameEntryShown(controller) &&
                MediaQuery.sizeOf(context).width < Breakpoints.rail)
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.s),
                child: RowSheet(
                  children: [
                    SheetRow(
                      key: const ValueKey('game-entry'),
                      icon: gameEntryIcon,
                      title: gameEntryLabel,
                      subtitle: 'Weiterspielen',
                      onTap: () => openStageRunner(context, controller),
                    ),
                  ],
                ),
              ),
            VisibleListenableBuilder(
              listenable: _updates,
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProfileHead(controller: controller),
                  const SizedBox(height: StageSpace.l),
                  ResponsiveGroups(children: _groups(context)),
                ],
              ),
            ),
            const SizedBox(height: StageSpace.xl),
            LogoutButton(controller: controller),
            const SizedBox(height: StageSpace.l),
            Center(
              child: VersionLink(
                controller: controller,
                label: '${Brand.name} · $appVersionLabel\n${Brand.subtitle}',
                style: StageText.note.copyWith(height: 1.5),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The member with picture, name and tasks. The whole head is one button
/// that opens the profile.
class _ProfileHead extends StatelessWidget {
  const _ProfileHead({required this.controller});
  final AppController controller;

  /// Lines the name up with the text of the rows below.
  static const double _radius = 28;

  @override
  Widget build(BuildContext context) {
    final user = controller.user;
    final scheme = Theme.of(context).colorScheme;
    final tasks = controller.isDemo
        ? 'Demokonto · Beispieldaten'
        : user?.roleIds.isNotEmpty == true
        ? controller.roleNames(user!.roleIds)
        : Brand.organization;
    return MergeSemantics(
      child: InkWell(
        borderRadius: StageRadius.sheetAll,
        onTap: () => openPage(context, ProfileScreen(controller: controller)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
          child: Row(
            children: [
              MemberAvatar(
                controller: controller,
                avatarId: user?.avatarId,
                initials: user?.initials ?? 'KR',
                radius: _radius,
              ),
              const SizedBox(width: StageSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.name ?? 'Ensemble',
                      style: StageText.section.copyWith(
                        fontSize: 20,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tasks,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (user?.isAdmin == true)
                      const Padding(
                        padding: EdgeInsets.only(top: StageSpace.s),
                        child: StatePill(
                          'Administration',
                          color: StageTheme.violet,
                        ),
                      )
                    else if (user?.canManageEvents == true)
                      const Padding(
                        padding: EdgeInsets.only(top: StageSpace.s),
                        child: StatePill(
                          'Termine verwalten',
                          color: StageTheme.green,
                        ),
                      ),
                    const SizedBox(height: StageSpace.xs),
                    Text(
                      'Profil bearbeiten',
                      style: StageText.chip.copyWith(color: scheme.primary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: StageSpace.s),
              Icon(
                Icons.chevron_right,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
              // Lines up with the arrows of the rows below.
              const SizedBox(width: StageSpace.m),
            ],
          ),
        ),
      ),
    );
  }
}
