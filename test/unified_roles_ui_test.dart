import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/account_permissions.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/admin/ui/management_screen.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/shared/audience/audience_picker_screen.dart';
import 'package:theater_app/shared/navigation.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

const _unifiedFeatures = [
  'rolePermissions',
  'accountRole',
  'accountPermissions',
  'cueEditing',
  'scriptEditor',
  'storyShares',
  'accountPasswordResetLink',
];

List<JsonMap> _roles() => [
  {
    'id': 'role-admin',
    'name': 'Admin',
    'permissions': ['admin'],
    'version': 1,
  },
  {
    'id': 'role-author',
    'name': 'Autor',
    'permissions': ['author'],
    'version': 1,
  },
  {
    'id': 'role-tech',
    'name': 'Technik',
    'permissions': ['cues'],
    'version': 1,
  },
  {
    'id': 'role-events',
    'name': 'Orga',
    'permissions': ['events'],
    'version': 1,
  },
  {
    'id': 'role-actor',
    'name': 'Schauspiel',
    'permissions': <String>[],
    'version': 1,
  },
];

/// Configures a [TestServer] with `rolePermissions` enabled and synchronized
/// member/account records.
TestServer _unifiedServer({
  List<JsonMap>? roles,
  List<JsonMap>? members,
  List<JsonMap>? accounts,
  int myPersonId = 1,
  String myUid = 'admin-uid',
  bool applyMutations = true,
  Future<http.Response>? Function(http.Request)? extraOverride,
}) {
  final server = TestServer()..userId = myUid;
  server.data['capabilities'] = {
    ...jsonMap(server.data['capabilities']),
    'features': _unifiedFeatures,
  };
  final roleList =
      roles ?? [for (final r in _roles()) jsonMap(jsonDecode(jsonEncode(r)))];
  final memberList =
      members ??
      [
        {
          'id': 1,
          'name': 'Alex Bühnenfreund',
          'roleIds': ['role-admin', 'role-actor'],
          'initials': 'AB',
          'active': true,
          'version': 2,
        },
        {
          'id': 2,
          'name': 'Robin Spielmann',
          'roleIds': ['role-actor'],
          'initials': 'RS',
          'active': true,
          'version': 3,
        },
        {
          'id': 3,
          'name': 'Toni Lichtblick',
          'roleIds': ['role-tech'],
          'initials': 'TL',
          'active': true,
          'version': 2,
        },
        {
          'id': 4,
          'name': 'Kim Kulisse',
          'roleIds': ['role-author'],
          'initials': 'KK',
          'active': true,
          'version': 4,
        },
        {
          'id': 5,
          'name': 'Sam Vorhang',
          'roleIds': ['role-tech'],
          'initials': 'SV',
          'active': true,
          'version': 5,
        },
      ];
  final accountList =
      accounts ??
      [
        {
          'uid': myUid,
          'personId': myPersonId,
          'name': 'Alex Bühnenfreund',
          'email': 'alex@example.test',
          'provider': 'google.com',
          'emailVerified': true,
          'identityReady': true,
          'status': 'approved',
          'role': 'admin',
          'permissions': <String>[],
          'version': 2,
        },
        {
          'uid': 'robin-uid',
          'personId': 2,
          'name': 'Robin Spielmann',
          'email': 'robin@example.test',
          'provider': 'password',
          'emailVerified': true,
          'identityReady': true,
          'status': 'approved',
          'role': 'member',
          'permissions': <String>[],
          'version': 2,
        },
        {
          'uid': 'toni-uid',
          'personId': 3,
          'name': 'Toni Lichtblick',
          'email': 'toni@example.test',
          'provider': 'password',
          'emailVerified': true,
          'identityReady': true,
          'status': 'suspended',
          'role': 'member',
          'permissions': ['cues'],
          'version': 2,
        },
        {
          'uid': 'kim-uid',
          'personId': 4,
          'name': 'Kim Kulisse',
          'email': 'kim@example.test',
          'provider': 'google.com',
          'emailVerified': true,
          'identityReady': true,
          'status': 'approved',
          'role': 'member',
          'permissions': ['author'],
          'version': 2,
        },
      ];

  server.data['personRoles'] = roleList;
  server.data['members'] = memberList;

  void syncAccountsFromRoles() {
    for (final a in accountList) {
      final pid = a['personId'];
      if (pid == null ||
          !const {'approved', 'suspended'}.contains(a['status'])) {
        continue;
      }
      final m = memberList
          .where((x) => intValue(x['id']) == intValue(pid))
          .firstOrNull;
      if (m == null) continue;
      final eff = effectiveRoleRights(
        jsonList(m['roleIds']).map((r) => r.toString()),
        roleList,
      );
      a['role'] = eff.admin ? 'admin' : 'member';
      a['permissions'] = eff.permissions;
      a['version'] = intValue(a['version'], 1) + 1;
    }
  }

  JsonMap currentUserJson() {
    final myMember = memberList
        .where((m) => intValue(m['id']) == myPersonId)
        .firstOrNull;
    final roleIds = myMember == null
        ? <String>[]
        : jsonList(myMember['roleIds']).map((r) => r.toString()).toList();
    final eff = effectiveRoleRights(roleIds, roleList);
    return {
      ...server.user,
      'personId': myPersonId,
      'displayName': myMember == null ? 'Admin' : textValue(myMember['name']),
      'role': eff.admin ? 'admin' : 'member',
      'roleIds': roleIds,
      'permissions': eff.permissions,
    };
  }

  server.override = (request) {
    final special = extraOverride?.call(request);
    if (special != null) return special;
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.endsWith('/auth/login')) {
      return Future.value(
        jsonResponse({
          'token': server.token,
          'expiresAt': '2027-01-01T00:00:00Z',
          'user': currentUserJson(),
        }),
      );
    }
    if (path.endsWith('/snapshot')) {
      if (server.offline) return Future.error(http.ClientException('offline'));
      return Future.value(
        jsonResponse({
          ...server.data,
          'user': currentUserJson(),
          'personRoles': roleList,
          'members': memberList.where((m) => m['active'] != false).toList(),
        }),
      );
    }
    if (path.endsWith('/admin/accounts')) {
      if (server.offline) return Future.error(http.ClientException('offline'));
      return Future.value(
        jsonResponse({
          'members': memberList,
          'accounts': accountList,
          'productions': server.data['productions'],
        }),
      );
    }
    if (path.endsWith('/actions')) {
      if (server.offline) return Future.error(http.ClientException('offline'));
      final body = jsonMap(jsonDecode(request.body));
      server.actionBodies.add(body);
      if (applyMutations) {
        switch (body['action']) {
          case 'personRole.save':
            final id = textValue(body['id'], 'role-new-${roleList.length + 1}');
            final idx = roleList.indexWhere((r) => r['id'] == id);
            final perms = body['permissions'] == null
                ? (idx >= 0
                      ? rolePermissionsOf(roleList[idx])
                      : const <String>[])
                : normalizeRolePermissions(
                    jsonList(body['permissions']).map((p) => p.toString()),
                  );
            final next = {
              'id': id,
              'name': textValue(body['name']),
              'permissions': perms,
              'version':
                  (idx >= 0 ? intValue(roleList[idx]['version']) : 0) + 1,
            };
            if (idx >= 0) {
              roleList[idx] = next;
            } else {
              roleList.add(next);
            }
            syncAccountsFromRoles();
            return Future.value(jsonResponse({'ok': true, 'id': id}));
          case 'member.save':
            final id = body['id'] == null ? 99 : intValue(body['id']);
            final idx = memberList.indexWhere((m) => intValue(m['id']) == id);
            final next = {
              if (idx >= 0) ...memberList[idx],
              'id': id,
              'name': textValue(body['name']).trim(),
              'active': body['active'] != false,
              'roleIds': jsonList(
                body['roleIds'],
              ).map((r) => r.toString()).toList(),
              'version':
                  (idx >= 0 ? intValue(memberList[idx]['version'], 1) : 0) + 1,
            };
            if (idx >= 0) {
              memberList[idx] = next;
            } else {
              memberList.add(next);
            }
            syncAccountsFromRoles();
            return Future.value(jsonResponse({'ok': true, 'id': id}));
          case 'account.approve':
            final uid = textValue(body['uid']);
            final pid = intValue(body['personId']);
            final mIdx = memberList.indexWhere((m) => intValue(m['id']) == pid);
            if (mIdx >= 0 && body['roleIds'] != null) {
              memberList[mIdx] = {
                ...memberList[mIdx],
                'roleIds': jsonList(
                  body['roleIds'],
                ).map((r) => r.toString()).toList(),
                'version': intValue(memberList[mIdx]['version'], 1) + 1,
              };
            }
            final aIdx = accountList.indexWhere((a) => a['uid'] == uid);
            if (aIdx >= 0) {
              accountList[aIdx] = {
                ...accountList[aIdx],
                'personId': pid,
                'status': 'approved',
                'version': intValue(accountList[aIdx]['version'], 1) + 1,
              };
            }
            syncAccountsFromRoles();
            return Future.value(jsonResponse({'ok': true}));
        }
      }
      return Future.value(jsonResponse({'ok': true}));
    }
    return null;
  };
  return server;
}

Future<AppController> _pump(
  WidgetTester tester,
  TestServer server,
  Widget Function(AppController) screen, {
  Size size = const Size(900, 1800),
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen(controller),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _open(
  WidgetTester tester,
  TestServer server,
  Widget Function(AppController) screen, {
  Size size = const Size(900, 2000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openPage(context, screen(controller)),
            child: const Text('Öffnen'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Öffnen'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  group('account_permissions unified RBAC helpers', () {
    test('normalizeRolePermissions applies implication rules and order', () {
      expect(
        normalizeRolePermissions(['events', 'admin', 'cues', 'script']),
        ['admin'],
      );
      expect(
        normalizeRolePermissions(['author', 'admin', 'events', 'script']),
        ['admin', 'author'],
      );
      expect(
        normalizeRolePermissions(['cues', 'script', 'author']),
        ['author'],
      );
      expect(normalizeRolePermissions(['cues', 'script']), ['script']);
      expect(normalizeRolePermissions(['cues', 'events']), ['events', 'cues']);
      expect(normalizeRolePermissions(['unknown', 'cues']), ['cues']);
    });

    test('effectiveRoleRights computes minimal effective rights across roles', () {
      final roles = _roles();
      final adminTech = effectiveRoleRights(
        ['role-admin', 'role-tech', 'role-events'],
        roles,
      );
      expect(adminTech.admin, isTrue);
      expect(adminTech.permissions, isEmpty);

      final adminAuthor = effectiveRoleRights(
        ['role-admin', 'role-author'],
        roles,
      );
      expect(adminAuthor.admin, isTrue);
      expect(adminAuthor.permissions, ['author']);

      final techAuthor = effectiveRoleRights(
        ['role-tech', 'role-author'],
        roles,
      );
      expect(techAuthor.admin, isFalse);
      expect(techAuthor.permissions, ['author']);

      final plain = effectiveRoleRights(['role-actor'], roles);
      expect(plain.admin, isFalse);
      expect(plain.permissions, isEmpty);
    });

    test('isOwnAdminRoleLocked locks only own last admin role', () {
      final roles = [
        ..._roles(),
        {
          'id': 'role-board',
          'name': 'Vorstand',
          'permissions': ['admin'],
          'version': 1,
        },
      ];
      // Own only admin role -> locked.
      expect(
        isOwnAdminRoleLocked(
          rolePermissionsSupported: true,
          currentUserPersonId: 1,
          memberId: 1,
          roleId: 'role-admin',
          selectedRoleIds: ['role-admin', 'role-author'],
          personRoles: roles,
        ),
        isTrue,
      );
      // Own Autor role -> NEVER locked!
      expect(
        isOwnAdminRoleLocked(
          rolePermissionsSupported: true,
          currentUserPersonId: 1,
          memberId: 1,
          roleId: 'role-author',
          selectedRoleIds: ['role-admin', 'role-author'],
          personRoles: roles,
        ),
        isFalse,
      );
      // Own admin role when holding a SECOND admin role -> unlocked.
      expect(
        isOwnAdminRoleLocked(
          rolePermissionsSupported: true,
          currentUserPersonId: 1,
          memberId: 1,
          roleId: 'role-admin',
          selectedRoleIds: ['role-admin', 'role-board'],
          personRoles: roles,
        ),
        isFalse,
      );
      // Another person's admin role -> unlocked.
      expect(
        isOwnAdminRoleLocked(
          rolePermissionsSupported: true,
          currentUserPersonId: 1,
          memberId: 2,
          roleId: 'role-admin',
          selectedRoleIds: ['role-admin'],
          personRoles: roles,
        ),
        isFalse,
      );
    });

    test('isRoleOwnAdminLocked protects only the current admin\'s sole admin role', () {
      final roles = [
        ..._roles(),
        {
          'id': 'role-board',
          'name': 'Vorstand',
          'permissions': ['admin'],
          'version': 1,
        },
      ];
      expect(
        isRoleOwnAdminLocked(
          rolePermissionsSupported: true,
          currentUserRoleIds: ['role-admin'],
          role: roles.first,
          personRoles: roles,
        ),
        isTrue,
      );
      expect(
        isRoleOwnAdminLocked(
          rolePermissionsSupported: true,
          currentUserRoleIds: ['role-admin', 'role-board'],
          role: roles.first,
          personRoles: roles,
        ),
        isFalse,
      );
      expect(
        isRoleOwnAdminLocked(
          rolePermissionsSupported: true,
          currentUserRoleIds: ['role-board'],
          role: roles.first,
          personRoles: roles,
        ),
        isFalse,
      );
    });

    test('RBAC rejection codes are marked hopeless (non-retryable)', () {
      for (final code in [
        'own_admin_protected',
        'last_admin',
        'role_managed',
      ]) {
        final action = PendingAction(
          id: '1',
          payload: const {'action': 'member.save'},
          createdAt: DateTime(2027),
          status: 'failed',
          lastErrorCode: code,
        );
        expect(action.retryable, isFalse, reason: code);
      }
      expect(
        PendingAction(
          id: '2',
          payload: const {'action': 'personRole.save'},
          createdAt: DateTime(2027),
        ).label,
        'Rolle',
      );
    });
  });

  group('RolesAdminScreen (unified mode)', () {
    testWidgets('shows permission pills and creates a role with rights', (
      tester,
    ) async {
      final server = _unifiedServer();
      await _pump(tester, server, (c) => RolesAdminScreen(controller: c));

      // Role rows show their attached App-Rechte pills.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('person-role-role-admin')),
          matching: find.widgetWithText(StatePill, 'Admin'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('person-role-role-author')),
          matching: find.widgetWithText(StatePill, 'Autor'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('person-role-role-actor')),
          matching: find.byType(StatePill),
        ),
        findsNothing,
      );

      // Creating a new role with Admin + Autor shows implication hints.
      await _tap(tester, find.text('Rolle anlegen'));
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Vorstand',
      );
      await tester.pump();
      await _tap(tester, find.byKey(const ValueKey('role-permission-admin')));

      // Admin implies events/cues/script (checked & disabled), NOT author!
      for (final p in [eventsPermission, cuesPermission, scriptPermission]) {
        final box = tester.widget<CheckboxListTile>(
          find.byKey(ValueKey('role-permission-$p')),
        );
        expect(box.value, isTrue, reason: p);
        expect(box.onChanged, isNull, reason: p);
      }
      expect(find.text('In „Admin“ enthalten'), findsNWidgets(3));
      final authorBox = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('role-permission-author')),
      );
      expect(authorBox.value, isFalse);
      expect(authorBox.onChanged, isNotNull);

      await _tap(tester, find.byKey(const ValueKey('role-permission-author')));
      await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));

      expect(server.actionBodies.single, {
        'action': 'personRole.save',
        'id': null,
        'version': null,
        'name': 'Vorstand',
        'permissions': ['admin', 'author'],
        'known': rolePermissionOrder,
      });
      expect(find.text('Rolle angelegt.'), findsOneWidget);
      expect(find.text('Vorstand'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'editing permissions on an existing role always confirms even with 0 active holders',
      (tester) async {
        final server = _unifiedServer();
        await _pump(tester, server, (c) => RolesAdminScreen(controller: c));

        // 'Orga' has 0 active holders, yet inactive holders may exist.
        await _tap(tester, find.byKey(const ValueKey('person-role-role-events')));
        await _tap(tester, find.byKey(const ValueKey('role-permission-author')));
        await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));

        expect(find.text('Rechte von „Orga“ ändern?'), findsOneWidget);
        expect(find.textContaining('auch inaktiven'), findsOneWidget);
        expect(find.textContaining('eigene Storys'), findsOneWidget);
        expect(server.actionBodies, isEmpty);

        await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
        expect(server.actionBodies.single, {
          'action': 'personRole.save',
          'id': 'role-events',
          'version': 1,
          'name': 'Orga',
          'permissions': ['events', 'author'],
          'known': rolePermissionOrder,
        });
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('locks own sole Admin role permission and guards offline edits', (
      tester,
    ) async {
      final server = _unifiedServer();
      final controller = await _pump(
        tester,
        server,
        (c) => RolesAdminScreen(controller: c),
      );

      // Own sole Admin role: Admin checkbox is locked, Autor is still editable.
      await _tap(tester, find.byKey(const ValueKey('person-role-role-admin')));
      final adminTile = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('role-permission-admin')),
      );
      expect(adminTile.value, isTrue);
      expect(adminTile.onChanged, isNull);
      expect(
        find.textContaining('Deine eigene Admin-Rolle kann nur ein anderer'),
        findsOneWidget,
      );
      final authorTile = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('role-permission-author')),
      );
      expect(authorTile.onChanged, isNotNull);

      // Going offline while editing permissions blocks save with inline notice.
      await _tap(tester, find.byKey(const ValueKey('role-permission-author')));
      server.offline = true;
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('role-permissions-offline')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern'))
            .onPressed,
        isNull,
      );
      await _tap(tester, find.text('Abbrechen'));
      expect(server.actionBodies, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('MemberEditorScreen & PersonAccessSection (unified mode)', () {
    testWidgets(
      'own admin locks Admin chip, allows toggling Autor with immediate session refresh, and hides Rechte bearbeiten',
      (tester) async {
        final server = _unifiedServer();
        final controller = await _pump(
          tester,
          server,
          (c) => MemberEditorScreen(
            controller: c,
            member: jsonMap(jsonList(server.data['members']).first),
          ),
        );

        expect(controller.user!.isAdmin, isTrue);
        expect(controller.user!.can(authorPermission), isFalse);

        // Own Admin chip is selected & locked; Autor chip is selectable.
        final adminChip = tester.widget<FilterChip>(
          find.byKey(const ValueKey('role-chip-role-admin')),
        );
        expect(adminChip.selected, isTrue);
        expect(adminChip.onSelected, isNull);
        expect(find.byKey(const ValueKey('own-admin-locked-note')), findsOneWidget);

        // Summary line shows "App-Rechte durch diese Rollen" + Admin pill.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('role-rights-summary')),
            matching: find.text('App-Rechte durch diese Rollen'),
          ),
          findsOneWidget,
        );

        // App-Zugang has NO "Rechte bearbeiten…" and shows updated calm copy.
        final section = find.byKey(const ValueKey('member-editor-account'));
        expect(
          find.descendant(of: section, matching: find.text('Rechte bearbeiten…')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: section,
            matching: find.textContaining('Sperren oder Löschen deines eigenen'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: section,
            matching: find.textContaining('Rollen oben erst mit „Speichern“'),
          ),
          findsOneWidget,
        );

        // Toggle Autor on self -> summary updates -> save confirms private drafts.
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-author')));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('role-rights-summary')),
            matching: find.widgetWithText(StatePill, 'Autor'),
          ),
          findsOneWidget,
        );
        await _tap(tester, find.byKey(EditorPage.save));
        expect(find.text('Zum Autor machen?'), findsOneWidget);
        expect(find.textContaining('Niemand sonst sieht sie'), findsOneWidget);
        await _tap(tester, find.widgetWithText(FilledButton, 'Erlauben'));

        expect(server.actionBodies.last['action'], 'member.save');
        expect(
          server.actionBodies.last['roleIds'],
          containsAll(['role-admin', 'role-actor', 'role-author']),
        );
        // Immediate session refresh without restart!
        expect(controller.user!.can(authorPermission), isTrue);
        expect(controller.outbox, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'other person editor hides Rechte bearbeiten, shows resting/pending qualifiers, and blocks offline rights edits',
      (tester) async {
        final server = _unifiedServer();
        final controller = await _pump(
          tester,
          server,
          (c) => MemberEditorScreen(
            controller: c,
            member: jsonMap(jsonList(server.data['members'])[2]), // Toni (suspended)
          ),
        );

        final section = find.byKey(const ValueKey('member-editor-account'));
        expect(
          find.descendant(of: section, matching: find.text('Rechte bearbeiten…')),
          findsNothing,
        );
        expect(
          find.descendant(of: section, matching: find.text('Wieder freigeben')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('role-rights-summary')),
            matching: find.text('App-Rechte durch diese Rollen (ruhen)'),
          ),
          findsOneWidget,
        );

        // Toggle Admin offline -> save disabled with clear problem text.
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-admin')));
        server.offline = true;
        await controller.refresh();
        await tester.pumpAndSettle();
        expect(
          find.text('App-Rechte lassen sich nur mit Verbindung ändern.'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(EditorPage.save))
              .onPressed,
          isNull,
        );
        expect(controller.outbox, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'B6: unsaved role edits prompt before linking account and reload member version after approval',
      (tester) async {
        final accounts = <JsonMap>[
          {
            'uid': 'admin-uid',
            'personId': 1,
            'name': 'Alex Bühnenfreund',
            'email': 'alex@example.test',
            'status': 'approved',
            'role': 'admin',
            'permissions': <String>[],
            'identityReady': true,
            'version': 2,
          },
          {
            'uid': 'pending-sam',
            'personId': null,
            'name': 'Sam Vorhang',
            'email': 'sam@example.test',
            'status': 'pending',
            'identityReady': true,
            'emailVerified': true,
            'version': 1,
          },
        ];
        final server = _unifiedServer(accounts: accounts);
        await _open(
          tester,
          server,
          (c) => MemberEditorScreen(
            controller: c,
            member: jsonMap(jsonList(server.data['members'])[4]), // Sam v5
          ),
        );

        // Change a role chip without saving, then tap "Konto verknüpfen".
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-actor')));
        await _tap(tester, find.byKey(const ValueKey('access-link')));
        expect(find.text('Änderungen zuerst speichern?'), findsOneWidget);

        // Save in-place first -> bumps Sam from v5 to v6 -> opens link sheet.
        await _tap(
          tester,
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Speichern'),
          ),
        );
        expect(server.actionBodies.last['action'], 'member.save');
        expect(server.actionBodies.last['version'], 5);
        expect(find.text('Konto für Sam Vorhang'), findsOneWidget);

        // Choose pending account -> opens AccountApprovalScreen with updated roles.
        await _tap(tester, find.text('sam@example.test'));
        expect(find.byType(AccountApprovalScreen), findsOneWidget);
        // Add Orga role during approval -> bumps Sam from v6 to v7.
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-events')));
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        expect(server.actionBodies.last['action'], 'account.approve');
        expect(server.actionBodies.last['memberVersion'], 6);
        expect(
          server.actionBodies.last['roleIds'],
          containsAll(['role-tech', 'role-actor', 'role-events']),
        );

        // Back in MemberEditorScreen: Sam now has Orga selected & version 7!
        expect(find.byType(MemberEditorScreen), findsOneWidget);
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-events')),
              )
              .selected,
          isTrue,
        );
        // Subsequent edit sends version 7 (no 409 version_conflict!).
        await tester.enterText(
          find.widgetWithText(TextField, 'Name'),
          'Sam Neu',
        );
        await tester.pump();
        await _tap(tester, find.byKey(EditorPage.save));
        expect(server.actionBodies.last['action'], 'member.save');
        expect(server.actionBodies.last['version'], 7);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'B7: returning from RolesAdminScreen reloads PersonAccessSection roster',
      (tester) async {
        var rosterLoads = 0;
        final server = _unifiedServer(
          extraOverride: (request) {
            if (request.url.path.contains('/admin/accounts')) rosterLoads++;
            return null;
          },
        );
        await _open(
          tester,
          server,
          (c) => MemberEditorScreen(
            controller: c,
            member: jsonMap(jsonList(server.data['members'])[1]), // Robin (Schauspiel)
          ),
        );
        final loadsBefore = rosterLoads;
        final section = find.byKey(const ValueKey('member-editor-account'));
        expect(
          find.descendant(of: section, matching: find.text('Termine verwalten')),
          findsNothing,
        );

        // Open RolesAdminScreen via "Rollen anpassen", add 'events' to Schauspiel.
        await _tap(tester, find.text('Rollen anpassen'));
        expect(find.byType(RolesAdminScreen), findsOneWidget);
        await _tap(tester, find.byKey(const ValueKey('person-role-role-actor')));
        await _tap(tester, find.byKey(const ValueKey('role-permission-events')));
        await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
        await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
        await tester.pageBack();
        await tester.pumpAndSettle();

        // PersonAccessSection reloaded and now shows 'Termine verwalten' pill!
        expect(rosterLoads, greaterThan(loadsBefore));
        expect(
          find.descendant(of: section, matching: find.text('Termine verwalten')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('version_conflict shows reload notice and recovers cleanly', (
      tester,
    ) async {
      var rejectOnce = true;
      final server = _unifiedServer(
        extraOverride: (request) {
          if (rejectOnce && request.url.path.contains('/actions')) {
            rejectOnce = false;
            return Future.value(
              jsonResponse({
                'error': 'Die Person wurde zwischenzeitlich geändert.',
                'code': 'version_conflict',
              }, 409),
            );
          }
          return null;
        },
      );
      await _open(
        tester,
        server,
        (c) => MemberEditorScreen(
          controller: c,
          member: jsonMap(jsonList(server.data['members'])[1]),
        ),
      );
      await _tap(tester, find.byKey(const ValueKey('role-chip-role-tech')));
      await _tap(tester, find.byKey(EditorPage.save));

      expect(find.byKey(const ValueKey('member-editor-conflict')), findsOneWidget);
      await _tap(tester, find.text('Aktuellen Stand laden'));
      expect(find.byKey(const ValueKey('member-editor-conflict')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('AccountsAdminScreen (unified mode)', () {
    testWidgets(
      'replaces Rechte bearbeiten with Person & Rollen bearbeiten opening MemberEditorScreen',
      (tester) async {
        final server = _unifiedServer();
        await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));

        await _tap(
          tester,
          find.descendant(
            of: find.byKey(const ValueKey('access-entry-2')),
            matching: find.byTooltip('Zugang verwalten'),
          ),
        );
        expect(find.text('Rechte bearbeiten…'), findsNothing);
        expect(find.text('Person & Rollen bearbeiten'), findsOneWidget);
        await _tap(tester, find.text('Person & Rollen bearbeiten'));
        expect(find.byType(MemberEditorScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AccountApprovalScreen (unified mode)', () {
    JsonMap pendingAccount(String name) => {
      'uid': 'new-uid',
      'name': name,
      'email': 'neu@example.test',
      'status': 'pending',
      'identityReady': true,
      'emailVerified': true,
      'version': 1,
    };

    testWidgets(
      'uses unified role chips, syncs roles per person, sends roleIds+memberVersion, and confirms Admin/Autor',
      (tester) async {
        final pending = pendingAccount('Sam Vorhang');
        final server = _unifiedServer(
          accounts: [
            {
              'uid': 'admin-uid',
              'personId': 1,
              'status': 'approved',
              'role': 'admin',
            },
            pending,
          ],
        );
        await _pump(
          tester,
          server,
          (c) => AccountApprovalScreen(
            controller: c,
            account: pending,
            accounts: [
              {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
              pending,
            ],
          ),
        );

        // No legacy Zugriff dropdown.
        expect(find.text('Zugriff'), findsNothing);
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(find.text('Rollen'), findsOneWidget);

        // Sam Vorhang (suggested, id 5) starts with Technik preselected.
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-tech')),
              )
              .selected,
          isTrue,
        );
        expect(
          find.text('App-Rechte durch diese Rollen (gelten ab Freigabe)'),
          findsOneWidget,
        );

        // Select Admin on Sam, then switch person to Robin (id 2, only Schauspiel):
        // Admin MUST NOT leak onto Robin!
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-admin')));
        await _tap(tester, find.byKey(const ValueKey('approval-pick-person')));
        await _tap(tester, find.text('Robin Spielmann'));
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-admin')),
              )
              .selected,
          isFalse,
        );
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-actor')),
              )
              .selected,
          isTrue,
        );

        // Toggle Autor on Robin -> approval asks explicit Autor confirmation.
        await _tap(tester, find.byKey(const ValueKey('role-chip-role-author')));
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        expect(find.text('Als Autor freigeben?'), findsOneWidget);
        expect(find.textContaining('Niemand sonst sieht sie'), findsOneWidget);
        await _tap(tester, find.widgetWithText(FilledButton, 'Freigeben'));

        expect(server.actionBodies.last, {
          'action': 'account.approve',
          'uid': 'new-uid',
          'version': 1,
          'personId': 2,
          'roleIds': ['role-actor', 'role-author'],
          'memberVersion': 3,
        });
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'confirms Admin approval even when the selected person already holds Admin',
      (tester) async {
        final pending = pendingAccount('Sam Vorhang');
        final server = _unifiedServer(
          members: [
            {
              'id': 1,
              'name': 'Alex Bühnenfreund',
              'roleIds': ['role-admin'],
              'active': true,
              'version': 2,
            },
            {
              'id': 5,
              'name': 'Sam Vorhang',
              'roleIds': ['role-admin'],
              'active': true,
              'version': 4,
            },
          ],
          accounts: [
            {'uid': 'admin-uid', 'personId': 1, 'status': 'approved', 'role': 'admin'},
            pending,
          ],
        );
        await _pump(
          tester,
          server,
          (c) => AccountApprovalScreen(
            controller: c,
            account: pending,
            accounts: [
              {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
              pending,
            ],
          ),
        );
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        expect(find.text('Mit Admin-Rechten freigeben?'), findsOneWidget);
        await _tap(tester, find.widgetWithText(FilledButton, 'Freigeben'));
        expect(server.actionBodies.last['roleIds'], ['role-admin']);
        expect(server.actionBodies.last['memberVersion'], 4);
      },
    );

    testWidgets(
      'late _refreshPeople never overwrites user-toggled role chips',
      (tester) async {
        final gate = Completer<void>();
        var snapshotCalls = 0;
        final pending = pendingAccount('Sam Vorhang');
        final server = _unifiedServer(
          accounts: [
            {'uid': 'admin-uid', 'personId': 1, 'status': 'approved', 'role': 'admin'},
            pending,
          ],
          extraOverride: (request) {
            if (request.url.path.contains('/snapshot')) {
              snapshotCalls++;
              // Delay the post-frame refresh initiated by AccountApprovalScreen.
              if (snapshotCalls == 2) {
                return gate.future.then((_) => null).then((_) => jsonResponse({
                  ...TestServer().data,
                  'capabilities': {'features': _unifiedFeatures},
                  'user': {
                    'userId': 'admin-uid',
                    'displayName': 'Alex',
                    'email': 'alex@example.test',
                    'role': 'admin',
                    'personId': 1,
                    'roleIds': ['role-admin'],
                  },
                  'personRoles': _roles(),
                  'members': [
                    {
                      'id': 1,
                      'name': 'Alex Bühnenfreund',
                      'roleIds': ['role-admin'],
                      'active': true,
                      'version': 2,
                    },
                    {
                      'id': 5,
                      'name': 'Sam Vorhang',
                      'roleIds': ['role-tech'],
                      'active': true,
                      'version': 5,
                    },
                  ],
                }));
              }
            }
            return null;
          },
        );
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = server.controller();
        addTearDown(controller.dispose);
        await signIn(controller);
        await tester.pumpWidget(
          MaterialApp(
            theme: StageTheme.build(Brightness.light),
            home: AccountApprovalScreen(
              controller: controller,
              account: pending,
              accounts: [
                {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
                pending,
              ],
              initialPersonId: 5,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // User toggles Orga while _refreshPeople is still in flight.
        await tester.ensureVisible(
          find.byKey(const ValueKey('role-chip-role-events')),
        );
        await tester.tap(find.byKey(const ValueKey('role-chip-role-events')));
        await tester.pump();

        // Late refresh finishes: user's toggled Orga chip MUST stay selected!
        gate.complete();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-events')),
              )
              .selected,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'version_conflict reloads person roles and memberVersion so second tap sends updated roleIds (B1a)',
      (tester) async {
        final pending = pendingAccount('Sam Vorhang');
        final members = <JsonMap>[
          {
            'id': 1,
            'name': 'Alex Bühnenfreund',
            'roleIds': ['role-admin'],
            'active': true,
            'version': 2,
          },
          {
            'id': 5,
            'name': 'Sam Vorhang',
            'roleIds': ['role-admin'],
            'active': true,
            'version': 4,
          },
        ];
        final sent = <JsonMap>[];
        final server = _unifiedServer(
          members: members,
          accounts: [
            {'uid': 'admin-uid', 'personId': 1, 'status': 'approved', 'role': 'admin'},
            pending,
          ],
          extraOverride: (request) {
            if (request.url.path.endsWith('/actions') ||
                request.url.path.endsWith('/actions/')) {
              final body = jsonMap(jsonDecode(request.body));
              if (body['action'] == 'account.approve') {
                sent.add(body);
                if (sent.length == 1) {
                  // Another admin removed Admin from Sam (v4 -> v5).
                  members[1]['roleIds'] = <String>[];
                  members[1]['version'] = 5;
                  return Future.value(
                    jsonResponse({
                      'error': 'Die Person wurde zwischenzeitlich geändert.',
                      'code': 'version_conflict',
                    }, 409),
                  );
                }
                return Future.value(jsonResponse({'ok': true}));
              }
            }
            return null;
          },
        );
        await _pump(
          tester,
          server,
          (c) => AccountApprovalScreen(
            controller: c,
            account: pending,
            accounts: [
              {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
              pending,
            ],
          ),
        );
        // Initially Admin is selected on Sam (v4).
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-admin')),
              )
              .selected,
          isTrue,
        );
        // First tap hits 409 version_conflict -> screen stays open and reloads roles!
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        await _tap(tester, find.widgetWithText(FilledButton, 'Freigeben'));
        expect(sent, hasLength(1));
        expect(sent.first['roleIds'], ['role-admin']);
        expect(sent.first['memberVersion'], 4);
        expect(find.byType(AccountApprovalScreen), findsOneWidget);
        expect(
          find.textContaining('aktuellen Rollen wurden neu geladen'),
          findsOneWidget,
        );
        // Admin chip is now UNSELECTED after reload.
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-admin')),
              )
              .selected,
          isFalse,
        );
        // Clear the SnackBar before tapping the bottom action bar again.
        ScaffoldMessenger.of(
          tester.element(find.byType(AccountApprovalScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        // Second tap approves cleanly with the reloaded empty roleIds + v5 (no Admin dialog).
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        expect(sent, hasLength(2));
        expect(sent.last['roleIds'], isEmpty);
        expect(sent.last['memberVersion'], 5);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'background refresh never pairs stale _selectedRoleIds with newer memberVersion (B1b)',
      (tester) async {
        final pending = pendingAccount('Sam Vorhang');
        final members = <JsonMap>[
          {
            'id': 1,
            'name': 'Alex Bühnenfreund',
            'roleIds': ['role-admin'],
            'active': true,
            'version': 2,
          },
          {
            'id': 5,
            'name': 'Sam Vorhang',
            'roleIds': ['role-admin'],
            'active': true,
            'version': 4,
          },
        ];
        final sent = <JsonMap>[];
        final server = _unifiedServer(
          members: members,
          accounts: [
            {'uid': 'admin-uid', 'personId': 1, 'status': 'approved', 'role': 'admin'},
            pending,
          ],
          extraOverride: (request) {
            if (request.url.path.endsWith('/actions') ||
                request.url.path.endsWith('/actions/')) {
              final body = jsonMap(jsonDecode(request.body));
              if (body['action'] == 'account.approve') {
                sent.add(body);
                return Future.value(
                  jsonResponse({
                    'error': 'Die Person wurde zwischenzeitlich geändert.',
                    'code': 'version_conflict',
                  }, 409),
                );
              }
            }
            return null;
          },
        );
        final controller = await _pump(
          tester,
          server,
          (c) => AccountApprovalScreen(
            controller: c,
            account: pending,
            accounts: [
              {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
              pending,
            ],
          ),
        );
        // Simulate a 45s BackgroundSync updating Sam in memberRecords (Admin removed, v4 -> v5)
        // while the approval screen is open.
        members[1]['roleIds'] = <String>[];
        members[1]['version'] = 5;
        await controller.refresh(silent: true);
        await tester.pumpAndSettle();

        // Admin still sees the snapshotted Admin chip; submitting MUST send the
        // snapshotted memberVersion (4), NEVER the background-refreshed v5!
        await _tap(
          tester,
          find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        );
        await _tap(tester, find.widgetWithText(FilledButton, 'Freigeben'));
        expect(sent, hasLength(1));
        expect(sent.single['roleIds'], ['role-admin']);
        expect(sent.single['memberVersion'], 4);
        // After 409 reload, the screen updates to v5 + empty roleIds.
        expect(
          tester
              .widget<FilterChip>(
                find.byKey(const ValueKey('role-chip-role-admin')),
              )
              .selected,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('MembersScreen, AudiencePickerScreen & ManagementScreen', () {
    testWidgets('work cleanly with Admin and Autor in personRoles', (
      tester,
    ) async {
      final server = _unifiedServer();
      await _pump(tester, server, (c) => MembersScreen(controller: c));
      expect(find.widgetWithText(ChoiceChip, 'Admin'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Autor'), findsOneWidget);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Autor'));
      expect(find.text('Kim Kulisse'), findsOneWidget);
      expect(find.text('Robin Spielmann'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        server,
        (c) => AudiencePickerScreen(
          controller: c,
          value: const Recipients(),
          title: 'Empfänger',
        ),
      );
      expect(find.text('Admin 1'), findsOneWidget);
      expect(find.text('Autor 1'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pump(tester, server, (c) => ManagementScreen(controller: c));
      expect(find.text('Rollen und App-Rechte verwalten'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Responsive layout & light/dark themes', () {
    final pending = {
      'uid': 'new-uid',
      'name': 'Maximiliane Baumgartner-Lindenthal',
      'email': 'maximiliane.baumgartner@example.test',
      'status': 'pending',
      'identityReady': true,
      'emailVerified': true,
      'version': 1,
    };
    final screens = <String, Widget Function(AppController)>{
      'RolesAdminScreen': (c) => RolesAdminScreen(controller: c),
      'MemberEditorScreen (own admin)': (c) => MemberEditorScreen(
        controller: c,
        member: c.memberRecords.first,
      ),
      'AccountApprovalScreen': (c) => AccountApprovalScreen(
        controller: c,
        account: pending,
        accounts: [
          {'uid': 'admin-uid', 'personId': 1, 'status': 'approved'},
          pending,
        ],
        initialPersonId: 5,
      ),
      'AccountsAdminScreen': (c) => AccountsAdminScreen(controller: c),
    };

    for (final MapEntry(:key, :value) in screens.entries) {
      for (final (size, scale, brightness) in [
        (const Size(320, 568), 2.0, Brightness.light),
        (const Size(390, 844), 1.0, Brightness.dark),
        (const Size(1280, 800), 1.0, Brightness.light),
      ]) {
        testWidgets(
          '$key fits ${size.width.round()}x${size.height.round()} @ ${scale}x (${brightness.name})',
          (tester) async {
            final server = _unifiedServer();
            await _pump(
              tester,
              server,
              value,
              size: size,
              textScale: scale,
              brightness: brightness,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('RoleEditorDialog fits 320x568 at 2.0x text scale', (
      tester,
    ) async {
      final server = _unifiedServer();
      await _pump(
        tester,
        server,
        (c) => RolesAdminScreen(controller: c),
        size: const Size(320, 568),
        textScale: 2.0,
      );
      await _tap(tester, find.byKey(const ValueKey('person-role-role-admin')));
      expect(find.text('Rolle bearbeiten'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
