import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_search.dart';

import 'story_fixture.dart';

void main() {
  StoryBook book({
    List<StoryCard> cards = const [],
    List<SourceRole> roles = const [],
    List<SourceScene> scenes = const [],
  }) => StoryBook.of(
    ScriptSource(productionId: 'x', cards: cards, roles: roles, scenes: scenes),
  );
  StoryCard page(String id, {String title = '', String text = ''}) =>
      StoryCard.of(
        CardKind.page,
        id: id,
        fields: {'title': title, 'text': text},
      );
  List<String> refs(StoryBook book, String query, {Set<CardKind>? kinds}) => [
    for (final hit in searchStory(book, query, kinds: kinds)) hit.ref,
  ];

  /// [text] with its marks in brackets.
  String marked(String text, List<StoryMark> marks) {
    var out = text;
    for (final mark in marks.reversed) {
      out = out.replaceRange(
        mark.start,
        mark.end,
        '[${text.substring(mark.start, mark.end)}]',
      );
    }
    return out;
  }

  group('in the bus play', () {
    late final story = storyEditor().story;

    test('finds every kind, with where it belongs', () {
      String line(String query) {
        final hit = searchStory(story, query).first;
        return '${hit.kind.name} ${hit.ref} | ${hit.title} | ${hit.where}';
      }

      expect(line('marta'), 'figure role:MARTA | MARTA | ');
      expect(
        line('fahrgast'),
        'figure card:fahrgast | Der letzte Fahrgast | Einfall',
      );
      expect(line('blaue'), 'scene scene:s2 | Szene 2 – Fahrt ins Blaue | ');
      expect(line('traum'), 'scene scene:s7 | Der Traum vom Zug | Ablage');
      expect(line('kommt der'), 'strand card:bus | Kommt der Bus noch? | ');
      expect(
        line('stuhl'),
        'beat card:stuhl | Er hält ihr den Stuhl | '
        'Marta und Paul · Szene 1 – Der Aushang',
      );
      expect(line('titel'), 'page card:titel | Titel? | Ideen');
      expect(
        line('eingestellt'),
        'event card:linie | Die Buslinie wird eingestellt | Vor 30 Jahren',
      );
      expect(
        line('stillstand'),
        'act card:akt2 | Stillstand | ab Szene 3 – An der Haltestelle',
      );
      expect(
        line('alte freunde'),
        'relation card:marta-paul | Alte Freunde | MARTA und PAUL',
      );
      expect(line('tragikomödie'), 'concept card:concept | Stoff | ');
    });

    test('every link leads somewhere', () {
      final opened = <String>[];
      final desk = storyDesk(storyEditor(), opened: opened);
      final hits = searchStory(story, 'e');
      expect(hits.length, greaterThan(20));
      for (final hit in hits) {
        expect(desk.open(hit.ref), isTrue, reason: hit.ref);
      }
    });

    test('reads the sheet of a character and of a scene', () {
      final hit = searchStory(story, 'Samstag niemand').first;
      expect(hit.ref, 'role:MARTA');
      expect(hit.label, 'Fürchtet');
      expect(
        marked(hit.excerpt, hit.marks),
        'Dass am [Samstag] [niemand] kommt.',
      );
      final scene = searchStory(story, 'falschen gründen').single;
      expect(scene.ref, 'scene:s1');
      expect(scene.label, 'Ausgang');
      expect(searchStory(story, 'landstraße').single.label, 'Ort');
      expect(searchStory(story, 'verfahren').single.label, 'Inhalt');
    });

    test('a scene is found by its number, the very one first', () {
      expect(refs(story, '3').first, 'scene:s3');
      expect(refs(story, 'szene 3').first, 'scene:s3');
    });

    test('a relation is found by either of the two', () {
      expect(refs(story, 'kind busfahrer'), contains('card:kind-fahrer'));
    });

    test('looks only for the kinds asked for', () {
      expect(
        searchStory(story, 'bus', kinds: {CardKind.page}).map((h) => h.ref),
        ['card:titel'],
      );
      expect(refs(story, ' '), isEmpty);
      expect(refs(story, 'gibtsnicht'), isEmpty);
    });
  });

  test('a title that begins with it, then titles, then texts', () {
    final story = book(
      cards: [
        page('inside', title: 'Abendlicht'),
        page('text', title: 'Ton', text: 'Mehr Licht bitte'),
        page('deep', title: 'Farben', text: 'Zwielicht'),
        page('word', title: 'Das Licht'),
        page('start', title: 'Lichter der Stadt'),
        page('exact', title: 'Licht'),
        page('untitled', text: 'Licht aus, dann Stille.'),
      ],
    );
    expect(refs(story, 'licht'), [
      'card:exact',
      'card:start',
      'card:untitled',
      'card:word',
      'card:inside',
      'card:text',
      'card:deep',
    ]);
  });

  test('needs all words, wherever they stand', () {
    final story = book(
      cards: [
        page('both', title: 'Brücke', text: 'Nebel am Morgen'),
        page('one', title: 'Brücke', text: 'Sonne'),
        page('title', title: 'Nebel an der Brücke'),
      ],
    );
    expect(refs(story, 'brücke nebel'), ['card:title', 'card:both']);
    expect(refs(story, 'nebel  brück'), ['card:title', 'card:both']);
  });

  test('case, umlauts and accents do not matter', () {
    final story = book(
      cards: [
        page('umlaut', title: 'Müller'),
        page('spelled', title: 'Mueller'),
        page('mac', title: 'Mu\u0308ller'),
        page('other', title: 'Mull'),
        page('street', title: 'Große Straße'),
        page('cafe', title: 'Café „Élan“'),
        page('soft', title: 'Kaf\u00adfee'),
      ],
    );
    const three = {'card:umlaut', 'card:spelled', 'card:mac'};
    for (final query in ['müller', 'MUELLER', 'Mu\u0308ller']) {
      expect(refs(story, query).toSet(), three, reason: query);
    }
    // Without the dots, for the hasty.
    expect(refs(story, 'muller').toSet(), {'card:umlaut', 'card:mac'});
    expect(refs(story, 'müll'), isNot(contains('card:other')));
    expect(refs(story, 'strasse'), ['card:street']);
    expect(refs(story, 'GROSSE'), ['card:street']);
    expect(refs(story, 'große'), ['card:street']);
    expect(refs(story, 'cafe elan'), ['card:cafe']);
    expect(refs(story, '"elan"'), ['card:cafe']);
    expect(refs(story, 'kaffee'), ['card:soft']);
  });

  test('marks whole letters, and the passage around them', () {
    expect(
      marked('Über den Müll', marksOf('Über den Müll', 'mue ub')),
      '[Üb]er den [Mü]ll',
    );
    expect(
      marked('Große Straße', marksOf('Große Straße', 'strass')),
      'Große [Straß]e',
    );
    final long =
        '${'Vorher war es still. ' * 40}Dann schlägt die\nGlocke '
        'zwölf. ${'Danach auch. ' * 40}';
    final hit = searchStory(
      book(
        cards: [page('a', title: 'Nacht', text: long)],
      ),
      'glocke zwölf',
    ).single;
    expect(hit.excerpt, startsWith('… '));
    expect(hit.excerpt, endsWith(' …'));
    expect(hit.excerpt.length, lessThan(180));
    expect(
      marked(hit.excerpt, hit.marks),
      contains('schlägt die [Glocke] [zwölf]. Danach'),
    );
    expect(hit.titleMarks, isEmpty);
    // Without anything in the text it shows how that begins.
    final title = searchStory(
      book(
        cards: [page('a', title: 'Nacht', text: long)],
      ),
      'nacht',
    ).single;
    expect(marked(title.title, title.titleMarks), '[Nacht]');
    expect(title.excerpt, startsWith('Vorher war es still.'));
    expect(title.marks, isEmpty);
  });

  test('a cut never goes through a word, however long, or a sign', () {
    for (final text in ['Donau' * 200, '😀' * 300, 'x${'😀' * 300} Donau']) {
      final hits = searchStory(book(cards: [page('a', text: text)]), 'donau');
      for (final hit in hits) {
        expect(
          hit.excerpt.runes.every((r) => r < 0xd800 || r > 0xdfff),
          isTrue,
        );
        for (final mark in hit.marks) {
          expect(mark.end, lessThanOrEqualTo(hit.excerpt.length));
        }
      }
      // Never fails to show how it begins either.
      final start = searchStory(
        book(
          cards: [page('b', title: 'Fluss', text: text)],
        ),
        'fluss',
      ).single;
      expect(
        start.excerpt.runes.every((r) => r < 0xd800 || r > 0xdfff),
        isTrue,
      );
    }
  });

  test('2,000 cards are searched while typing', () {
    final cards = [
      for (var i = 0; i < 2000; i++)
        page(
          'p$i',
          title: 'Gedanke Nummer $i',
          text: 'Wörter über den Abend, der müde wird. ' * 12,
        ),
    ];
    final story = book(cards: cards);
    searchStory(story, 'warm');
    final watch = Stopwatch()..start();
    for (final query in ['a', 'ab', 'abe', 'abend', 'abend müde', 'nichtda']) {
      for (final hit in searchStory(story, query).take(20)) {
        hit
          ..excerpt
          ..titleMarks;
      }
    }
    final each = watch.elapsedMilliseconds / 6;
    // A few milliseconds on their own; a busy machine takes longer.
    expect(each, lessThan(1500));

    // After a change only the card that changed is read again.
    final changed = book(
      cards: [
        ...cards.skip(1),
        page('neu', title: 'Abendrot'),
      ],
    );
    watch.reset();
    expect(refs(changed, 'abendrot'), ['card:neu']);
    expect(watch.elapsedMilliseconds, lessThan(1500));
    printOnFailure('$each ms');
  });
}
