import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_rank.dart';

import 'script_editor_ui_memory.dart';

void main() {
  test('places between others stay in order and short', () {
    var last = '';
    for (var i = 0; i < 2000; i++) {
      final next = rankBetween(last, '');
      expect(next.compareTo(last), greaterThan(0));
      last = next;
    }
    expect(last.length, lessThanOrEqualTo(5));
    var first = 'i';
    for (var i = 0; i < 2000; i++) {
      final next = rankBetween('', first);
      expect(next.compareTo(first), lessThan(0));
      first = next;
    }
    expect(first.length, lessThanOrEqualTo(5));
    // Always at the same spot: grows, but keeps its order.
    var low = 'i', high = rankBetween('i', '');
    for (var i = 0; i < 200; i++) {
      final middle = rankBetween(low, high);
      expect(middle.compareTo(low), greaterThan(0));
      expect(middle.compareTo(high), lessThan(0));
      i.isEven ? low = middle : high = middle;
    }
  });

  test('a role gets its sheet with the first word on it', () {
    final editor = MemoryEditor(lakeSource());
    editor.writeFigure('role:ANNA', {'want': 'Weg vom See', 'text': 'Trotzig'});
    final anna = editor.story.figure('role:ANNA')!;
    expect(anna['want'], 'Weg vom See');
    expect(anna.role!.description, 'Trotzig');
    expect(anna.card!.id, 'figure:ANNA');
    expect(editor.hasUnpublished, isTrue, reason: 'the fake counts the role');
    editor.undo();
    expect(editor.story.figure('role:ANNA')!.card, isNull);
    expect(editor.story.figure('role:ANNA')!.text, '');
  });

  test('an idea becomes a role and keeps its sheet and links', () {
    final editor = MemoryEditor(lakeSource());
    final ref = editor.addFigure('Fährmann', fields: {'text': 'Schweigt'});
    final page = editor.addPage(text: 'Woher kommt er?', links: [ref]);
    expect(editor.source.roles.map((r) => r.name), isNot(contains('FÄHRMANN')));
    final role = editor.takeIntoPlay(ref)!;
    final book = editor.story;
    expect(book.figure('role:$role')!.name, 'FÄHRMANN');
    expect(book.figure('role:$role')!.text, 'Schweigt');
    expect(book.figure(ref), same(book.figure('role:$role')));
    expect(book.pagesFor('role:$role').single.id, page);
  });

  test('nothing written about an idea is lost on its way into the play', () {
    final editor = MemoryEditor(lakeSource())
      ..updateRole('ANNA', description: 'Wohnt am See');
    // Known by its name, and still by the id it had first.
    editor.updateRole('ANNA', name: 'ANNE');
    final anna = editor.addFigure('Anna', fields: {'text': 'Schwimmt nachts'});
    expect(editor.takeIntoPlay(anna), 'ANNA');
    expect(
      editor.story.figure('role:ANNA')!.role!.description,
      'Wohnt am See\n\nSchwimmt nachts',
    );
    expect(editor.story.figure('role:ANNA')!.card!.text, '');
    editor.undo();
    expect(editor.story.figure(anna)!.text, 'Schwimmt nachts');

    final long = 'Er wartet. ' * 600;
    final cook = editor.addFigure('Koch', fields: {'text': long});
    final role = editor.takeIntoPlay(cook)!;
    expect(editor.story.figure('role:$role')!.text, '');
    expect(editor.story.pagesFor('role:$role').single.text, long);

    // A second sheet for the same role would hide the first.
    final other = editor.addFigure('Koch');
    expect(editor.takeIntoPlay(other), isNull);
    expect(editor.takeIntoPlay(editor.addFigure('K' * 121)), isNull);
  });

  test('there is room between cards that share a place', () {
    final editor = MemoryEditor(lakeSource());
    for (final id in ['a', 'b', 'c', 'd']) {
      editor.addCard(
        CardKind.event,
        id: id,
        fields: {'title': id, 'order': id == 'd' ? 'k' : 'i'},
      );
    }
    String line() => editor.story.events.map((e) => e.title).join();
    editor.moveCard('d', editor.story.events, after: 'a');
    expect(line(), 'adbc');
    editor.undo();
    expect(line(), 'abcd');
    expect(editor.card('b')!.order, 'i', reason: 'one step takes it all back');
    editor.addEvent(title: 'X', after: 'b');
    expect(line(), 'abXcd');
    editor.moveCard('c', editor.story.events);
    expect(line(), 'cabXd');
  });

  test('merging roles takes the story along', () {
    final editor = MemoryEditor(lakeSource());
    editor
      ..writeFigure('role:BENNO', {'fear': 'Stille'})
      ..writeFigure('role:CLARA', {'fear': 'Lärm'});
    final relation = editor.addRelation('role:ANNA', 'role:BENNO');
    editor.mergeRoles(from: 'BENNO', into: 'CLARA');
    final book = editor.story;
    expect(book.figure('role:CLARA')!['fear'], 'Lärm');
    expect(book.figures.last.inPlay, isFalse);
    expect(book.figures.last.name, 'BENNO');
    expect(book.figures.last['fear'], 'Stille');
    expect(book.card(relation)!.links, ['role:ANNA', 'role:CLARA']);
    editor.undo();
    expect(editor.story.figure('role:BENNO')!['fear'], 'Stille');
    expect(editor.story.card(relation)!.links, ['role:ANNA', 'role:BENNO']);
  });

  test('a beat becomes a scene, strands take their beats along', () {
    final editor = MemoryEditor(lakeSource());
    final strand = editor.addStrand(title: 'Der Brief');
    final beat = editor.addBeat(
      strand: strand,
      title: 'Anna findet ihn',
      text: 'Unter dem Steg',
    );
    expect(editor.story.looseBeats.single.id, beat);
    final scene = editor.sceneFromBeat(beat, after: 's1');
    expect(editor.story.scene(scene)!.summary, 'Unter dem Steg');
    expect(editor.story.beatsIn(scene).single.id, beat);
    expect(editor.story.strandsIn(scene).single.id, strand);
    editor.deleteStrand(strand);
    expect(editor.source.cards, isEmpty);
    editor.undo();
    expect(editor.source.cards, hasLength(2));
  });

  test('acts reach until the next one', () {
    final editor = MemoryEditor(lakeSource());
    editor
      ..addAct(scene: 's2', title: 'Zwei')
      ..addAct(scene: 's1', title: 'Eins');
    final book = editor.story;
    expect([for (final act in book.acts) act.title], ['Eins', 'Zwei']);
    expect(book.actOf('s1')!.title, 'Eins');
    expect(book.actOf('s3')!.title, 'Zwei');
  });

  test('what counts for the ensemble has no story', () {
    final editor = MemoryEditor(lakeSource())..addPage(text: 'Geheim');
    expect(editor.source.played.cards, isEmpty);
    expect(
      ScriptSource.fromJson(editor.source.toJson()).cards.single.text,
      'Geheim',
    );
  });
}
