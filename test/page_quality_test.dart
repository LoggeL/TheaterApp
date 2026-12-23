import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_shell.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/absences/absences.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/casting/casting.dart';
import 'package:theater_app/features/changelog/changelog.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/feedback/feedback.dart';
import 'package:theater_app/features/me/me.dart';
import 'package:theater_app/features/messages/messages.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/features/productions/productions.dart';
import 'package:theater_app/features/profile/profile.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/settings/settings.dart';
import 'package:theater_app/features/slots/slots.dart';
import 'package:theater_app/features/sync/sync.dart';
import 'package:theater_app/features/today/today.dart';

import 'package:theater_app/features/forms/ui/form_editor_screen.dart';
import 'package:theater_app/features/forms/ui/form_response_screen.dart';
import 'package:theater_app/features/forms/ui/form_submissions_screen.dart';
import 'package:theater_app/features/forms/ui/forms_admin_screen.dart';
import 'package:theater_app/features/galleries/galleries.dart';
import 'package:theater_app/features/auth/auth.dart';
import 'package:theater_app/core/models.dart';

import 'app_controller_test.dart' show fixedNow, jsonResponse, signIn;
import 'messages_test.dart' show message;
import 'page_quality.dart';
import 'probentag_fixture.dart';

const _production = DemoData.mainProductionId;

final _pages = <String, Widget Function(AppController, DeviceServices)>{
  'Heute': (c, d) => Scaffold(
    body: TodayScreen(controller: c, onPlan: () {}, onScripts: () {}),
  ),
  'Termine': (c, d) => Scaffold(body: ScheduleScreen(controller: c)),
  'the scripts': (c, d) => Scaffold(body: ProductionsScreen(controller: c)),
  'Post': (c, d) => Scaffold(body: CommunicationScreen(controller: c)),
  'Ich': (c, d) => Scaffold(
    body: MyAreaScreen(controller: c, devices: d),
  ),
  'the settings': (c, d) => SettingsScreen(controller: c, devices: d),
  'the notification settings': (c, d) =>
      NotificationSettingsScreen(controller: c, devices: d),
  'an event': (c, d) => EventDetailScreen(controller: c, eventId: 'naechste'),
  'a poll': (c, d) => PollDetailScreen(controller: c, pollId: 'poll'),
  'the absences': (c, d) => AbsencesScreen(controller: c),
  'a new absence': (c, d) => AddAbsenceScreen(controller: c),
  'the reader': (c, d) =>
      ScriptReaderScreen(controller: c, productionId: _production),
  'learning lines': (c, d) =>
      LineLearningScreen(controller: c, productionId: _production),
  'a new script': (c, d) => NewScriptScreen(controller: c),
  'text from a deleted draft': (c, d) => LostScriptScreen(
    controller: c,
    script: (
      productionId: 'entwurf',
      title: 'Der letzte Bus nach Kaiserslautern',
      text: 'Szene 1 – Die Haltestelle\nOMA ERNA: Kommt der heute noch?',
    ),
  ),
  'changing a line': (c, d) => _line(c),
  'a new cue': (c, d) => _line(c, adding: true),
  'the Terminfinder': (c, d) => SlotPoolsScreen(controller: c),
  'a Terminfinder': (c, d) =>
      SlotPoolScreen(controller: c, poolId: 'demo-photos'),
  'the ensemble': (c, d) => MembersScreen(controller: c),
  'the profile of a member': (c, d) =>
      MemberProfileScreen(controller: c, personId: 2),
  'the own profile': (c, d) => ProfileScreen(controller: c),
  'the changelog': (c, d) => const ChangelogScreen(isAdmin: false),
  'the sync page': (c, d) => SyncScreen(controller: c),
  'the feedback form': (c, d) => FeedbackFormScreen(controller: c),
  'the hub': (c, d) => AdminSectionPage(controller: c),
  'managing events': (c, d) => EventsAdminScreen(controller: c),
  'a new event': (c, d) => EventEditorScreen(controller: c),
  'changing an event': (c, d) =>
      EventEditorScreen(controller: c, event: c.eventById('naechste')),
  'a new poll': (c, d) => PollEditorScreen(controller: c),
  'a new Terminfinder': (c, d) => SlotPoolEditorScreen(controller: c),
  'writing a post': (c, d) => MessageComposerScreen(controller: c),
  'sending a push': (c, d) => PushAdminScreen(controller: c),
  'people and access': (c, d) => AccountsAdminScreen(controller: c),
  'changing a person': (c, d) =>
      MemberEditorScreen(controller: c, member: c.memberRecords.first),
  'the roles': (c, d) => RolesAdminScreen(controller: c),
  'the plays': (c, d) => ProductionsAdminScreen(controller: c),
  'changing a play': (c, d) => ProductionEditorScreen(
    controller: c,
    production: c.productionRecords.first,
  ),
  'the cast': (c, d) => CastingScreen(controller: c, productionId: _production),
  'the overview of a play': (c, d) =>
      ProductionOverviewScreen(controller: c, productionId: _production),
  'the forms': (c, d) => FormsAdminScreen(controller: c),
  'a new form': (c, d) => FormEditorScreen(controller: c),
  'a form to fill in': (c, d) =>
      FormResponseScreen(controller: c, messageId: 'form'),
  'the answers to a form': (c, d) =>
      FormSubmissionsScreen(controller: c, messageId: 'form'),
  'the albums': (c, d) => GalleryListScreen(controller: c),
  'an album': (c, d) => GalleryScreen(controller: c, gallery: _album),
  'the own feedback': (c, d) => MyFeedbackScreen(controller: c),
  'a feedback': (c, d) =>
      FeedbackTicketScreen(controller: c, ticketId: 'ticket'),
  'all feedback': (c, d) => FeedbackAdminScreen(controller: c),
  'a feedback for admins': (c, d) =>
      FeedbackTicketScreen(controller: c, ticketId: 'ticket', admin: true),
  'the old sign-in': (c, d) => WelcomeScreen(controller: c),
  'changing the password': (c, d) => PasswordScreen(controller: c),
};

/// The page to change the first spoken line, or to add a cue beside it.
Widget _line(AppController c, {bool adding = false}) {
  final document = c.scripts[_production]!;
  return LiveLineScreen(
    controller: c,
    document: document,
    cue: document.cues.firstWhere((cue) => cue.kind == 'dialogue'),
    adding: adding,
  );
}

const _album = {'id': 'g', 'title': 'Probenwochenende im Schullandheim'};

const _form = {
  'id': 'template',
  'version': 2,
  'title': 'Anmeldung zum Probenwochenende',
  'description': 'Bitte bis Freitag ausfüllen.',
  'signatureRequired': true,
  'confirmationText': 'Ich bestätige diese Angaben.',
  'archived': false,
  'fields': [
    {'id': 'a', 'type': 'text', 'label': 'Teilnehmer', 'required': true},
    {'id': 'b', 'type': 'multiline', 'label': 'Unverträglichkeiten'},
    {'id': 'c', 'type': 'date', 'label': 'Anreise', 'required': true},
    {'id': 'd', 'type': 'checkbox', 'label': 'Ich bringe Bettwäsche mit'},
    {
      'id': 'e',
      'type': 'choice',
      'label': 'Unterbringung',
      'options': ['Mehrbettzimmer', 'Einzelzimmer'],
    },
  ],
};

String _ago(int hours) =>
    fixedNow.subtract(Duration(hours: hours)).toUtc().toIso8601String();

JsonMap _said(String id, String text, int hours, {bool admin = false}) => {
  'id': id,
  'from': admin ? 'admin' : 'member',
  'text': text,
  'at': _ago(hours),
  'author': {
    'personId': admin ? 1 : 7,
    'name': admin ? 'Robin Beispiel' : 'Kim Beispiel',
  },
};

JsonMap _ticket(String id, String text, String status) => {
  'id': id,
  'message': text,
  'category': 'bug',
  'status': status,
  'createdAt': _ago(30),
  'updatedAt': _ago(2),
  'version': 2,
  'appVersion': '0.17.0',
  'platform': 'android',
  'author': {'uid': 'kim', 'personId': 7, 'name': 'Kim Beispiel'},
  'messages': [
    _said('$id-0', text, 30),
    if (status == 'answered')
      _said('$id-1', 'Danke, ist korrigiert.', 2, admin: true),
  ],
  'lastActivityAt': _ago(2),
  'unread': status == 'answered' ? 1 : 0,
  'closedBy': status == 'closed' ? {'role': 'admin', 'name': 'Robin'} : null,
};

/// What the pages load on their own, by the end of the path.
JsonMap? _remote(String path) {
  final tickets = [
    _ticket('ticket', 'Die Szenenliste lädt nicht.', 'answered'),
    _ticket('two', 'Mehr Platz für Notizen.', 'open'),
    _ticket('three', 'Kalender im Querformat?', 'closed'),
  ];
  if (path.endsWith('/forms/templates')) {
    return {
      'templates': [_form],
    };
  }
  if (path.endsWith('/submissions')) {
    return {
      'submissions': [
        for (final (i, name) in ['Kim Beispiel', 'Robin Beispiel'].indexed)
          {
            'id': 's$i',
            'personId': 7 + i,
            'personName': name,
            'submittedAt': _ago(i + 1),
          },
      ],
    };
  }
  if (path.endsWith('/forms/messages/form')) {
    return {
      'form': _form,
      'mySubmission': null,
      'submissionGeneration': 0,
      'addressedToMe': true,
    };
  }
  if (path.endsWith('/galleries/g')) {
    return {
      'gallery': _album,
      'assets': [
        for (var i = 0; i < 6; i++)
          {
            'id': '$i',
            'path': '/galleries/g/assets/$i',
            'previewPath': '/galleries/g/assets/$i?size=preview',
            'type': 'IMAGE',
          },
      ],
      'nextOffset': null,
      'total': 6,
    };
  }
  if (path.endsWith('/galleries')) {
    return {
      'galleries': [
        {..._album, 'count': 6},
        {'id': 'h', 'title': 'Premiere', 'count': 1},
      ],
    };
  }
  if (path.endsWith('/admin/feedback')) return {'feedback': tickets};
  if (path.contains('/feedback/ticket')) return {'ticket': tickets.first};
  if (path.endsWith('/feedback')) return {'tickets': tickets, 'unread': 1};
  return null;
}

Future<(AppController, DeviceServices)> _start() async {
  final server = ensembleServer();
  server.data['messages'] = [
    message('m1', 'Heizung läuft wieder'),
    message('m2', 'Neue Parkplatzregelung', read: true),
  ];
  final features = server.data['capabilities'];
  server.data['capabilities'] = {
    ...jsonMap(features),
    'features': {
      ...jsonList(jsonMap(features)['features']),
      'forms',
      'feedback',
      'feedbackTickets',
      'scriptEditor',
    }.toList(),
  };
  server.data['productions'] = [
    for (final play in jsonList(server.data['productions']).map(jsonMap))
      {
        ...play,
        'scriptSource': play['id'] == _production ? 'app' : 'legacy',
        'scriptEdition': 1,
      },
    const {
      'id': 'entwurf',
      'title': 'Der letzte Bus nach Kaiserslautern',
      'scriptSource': 'app',
      'scriptDraft': true,
    },
  ];
  server.override = (request) {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.contains('/assets/')) {
      return Future.value(http.Response('', 404));
    }
    final body = _remote(path);
    return body == null ? null : Future.value(jsonResponse(body));
  };
  final c = server.controller();
  await signIn(c);
  await c.loadScript(_production);
  return (c, DeviceServices(c, onTarget: (_) {}, onForegroundMessage: (_) {}));
}

/// Every page a member or an admin comes across, measured by the same rules.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    // Widths have to be those of the app, not of the square test font.
    await loadRoboto();
  });

  for (final MapEntry(key: name, value: page) in _pages.entries) {
    testPage(
      name,
      (tester, brightness) async {
        final (c, d) = await _start();
        await tester.pumpWidget(stageApp(page(c, d), brightness: brightness));
        return c.dispose;
      },
      // The lines of the script are the text itself, as high as they read.
      targets: name != 'the reader',
    );
  }
}
