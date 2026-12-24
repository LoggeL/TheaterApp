import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_words.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';

import 'probentag_fixture.dart' show loadRoboto;
import 'script_editor_planning_fixture.dart' show busPlay, readPlay;
import 'script_editor_ui_memory.dart' show MemoryEditor;

export 'probentag_fixture.dart' show loadRoboto, setDevice, stageApp;
export 'script_editor_ui_memory.dart' show MemoryEditor;

/// The invented bus play (`busPlay`: five played scenes `s1` … `s6`, a parked
/// one `s7`, roles by their names) with a story behind it that uses every
/// kind of card. The ids of the cards speak for themselves.
MemoryEditor storyEditor({bool isDraft = true}) {
  final editor = MemoryEditor(readPlay(busPlay), isDraft: isDraft);
  void card(CardKind kind, String id, Map<String, Object?> fields) =>
      editor.addCard(kind, id: id, fields: fields);
  editor
    ..writeConcept({
      'logline':
          'Ein Ausflug ins Blaue endet an einer Haltestelle, an der seit '
          'Jahren kein Bus mehr hält.',
      'premise': 'Wer immer nur mitfährt, kommt nirgends an.',
      'theme': 'Mut, Heimat, verpasste Gelegenheiten',
      'genre': 'Tragikomödie',
      'audience': 'Ab 12 Jahren',
      'minutes': '90',
      'text':
          'Marta organisiert jedes Jahr die Fahrt ihres Vereins. Diesmal '
          'fährt nur noch eine Handvoll mit.\n\nNiemand sagt, warum.',
    })
    ..writeFigure('role:MARTA', {
      'text': 'Hält den Verein zusammen und hat selbst keinen Halt.',
      'weight': 'main',
      'age': 'Mitte 50',
      'want': 'Dass alles bleibt, wie es war.',
      'need': 'Loslassen dürfen.',
      'fear': 'Dass am Samstag niemand kommt.',
      'voice': 'Kurze Sätze, beantwortet Fragen mit Aufträgen.',
      'people': ['7', '12'],
    })
    ..writeFigure('role:PAUL', {
      'weight': 'main',
      'want': 'Nicht beim Umzug helfen müssen.',
      'people': ['3'],
    })
    ..writeFigure('role:KIND', {
      'secret': 'Es ist der Busfahrer, als er klein war.',
      'guest': 'Nichte von Clara',
    });
  card(CardKind.figure, 'fahrgast', {
    'title': 'Der letzte Fahrgast',
    'text': 'Sitzt hinten im Bus und wird von niemandem bemerkt.',
    'order': 'i',
  });
  card(CardKind.scene, 'scene:s1', {
    'scene': 's1',
    'goal': 'Marta will Paul zum Mitfahren bringen.',
    'conflict': 'Paul hat keine Lust.',
    'outcome': 'Er fährt mit, aus den falschen Gründen.',
    'level': '2',
  });
  card(CardKind.scene, 'scene:s3', {'scene': 's3', 'level': '4'});
  card(CardKind.strand, 'bus', {
    'title': 'Kommt der Bus noch?',
    'text': 'Die Gruppe strandet und muss sich selbst helfen.',
    'question': 'Kommen sie vor Mitternacht heim?',
    'color': 'red',
    'weight': 'main',
    'order': 'i',
  });
  card(CardKind.strand, 'paar', {
    'title': 'Marta und Paul',
    'color': 'teal',
    'order': 'j',
  });
  void beat(
    String id,
    String strand,
    String scene,
    String order,
    String title, [
    Map<String, Object?> more = const {},
  ]) => card(CardKind.beat, id, {
    'strand': strand,
    'scene': scene,
    'order': order,
    'title': title,
    ...more,
  });
  beat('aushang', 'bus', 's1', 'i', 'Der Aushang', {
    'step': 'setup',
    'done': true,
  });
  beat('panne', 'bus', 's3', 'k', 'Der Schlüssel ist weg', {
    'step': 'turn',
    'text': 'Der Busfahrer tut, als hätte er ihn nie gehabt.',
  });
  beat('finale', 'bus', '', 'm', 'Der Bus fährt ohne sie', {'step': 'climax'});
  beat('stuhl', 'paar', 's1', 'j', 'Er hält ihr den Stuhl');
  beat('bank', 'paar', 's3', 'l', 'Nur eine Bank für drei');
  card(CardKind.act, 'akt1', {'title': 'Aufbruch', 'scene': 's1'});
  card(CardKind.act, 'akt2', {'title': 'Stillstand', 'scene': 's3'});
  card(CardKind.relation, 'marta-paul', {
    'title': 'Alte Freunde',
    'text': 'Sie verlässt sich auf ihn.',
    'back': 'Er weiß es und drückt sich.',
    'color': 'amber',
    'links': ['role:MARTA', 'role:PAUL'],
    'order': 'i',
  });
  card(CardKind.relation, 'kind-fahrer', {
    'title': 'Dieselbe Person',
    'color': 'violet',
    'links': ['role:KIND', 'role:BUSFAHRER'],
    'order': 'j',
  });
  card(CardKind.event, 'linie', {
    'title': 'Die Buslinie wird eingestellt',
    'when': 'Vor 30 Jahren',
    'order': 'i',
    'links': ['role:BUSFAHRER'],
  });
  card(CardKind.event, 'fahrt', {
    'title': 'Die Fahrt beginnt',
    'when': 'Samstag, 18 Uhr',
    'scene': 's2',
    'order': 'j',
  });
  card(CardKind.page, 'titel', {
    'title': 'Titel?',
    'text': 'Endstation\nLetzte Fahrt\nDer Bus um Mitternacht',
    'folder': pageFolders.first,
    'pinned': true,
    'order': 'i',
  });
  card(CardKind.page, 'frage', {
    'title': 'Warum merkt niemand den Fahrgast?',
    'state': 'question',
    'order': 'j',
    'links': ['card:fahrgast', 'scene:s3'],
  });
  card(CardKind.page, 'recherche', {
    'title': 'Wie eine Vereinsfahrt abläuft',
    'text': 'Kaffee um drei, Rückfahrt spätestens um elf.',
    'folder': pageFolders[1],
    'order': 'k',
  });
  editor.hasUnpublished = false;
  return editor;
}

/// The desk of [editor]; what is opened from it is noted in [opened].
StoryDesk storyDesk(ScriptEditor editor, {List<String>? opened}) {
  final desk = StoryDesk(
    editor: editor,
    title: 'Der letzte Bus',
    openBlock: (id) => opened?.add('block:$id'),
    openScene: (id) => opened?.add('scene:$id'),
    show: (area) => opened?.add(area.name),
  );
  addTearDown(desk.dispose);
  return desk;
}

/// Roboto and the icons, so that a picture looks like the app.
Future<void> loadStoryFonts() async {
  await loadRoboto();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

/// Writes what is on screen to `$STORY_SHOTS/<name>.png`, to look at it;
/// without that variable nothing happens.
Future<void> shoot(WidgetTester tester, String name) async {
  final dir = Platform.environment['STORY_SHOTS'];
  if (dir == null || dir.isEmpty) return;
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$dir/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
