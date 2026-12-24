import 'dart:math';

import 'story_card.dart';

const _digits = '0123456789abcdefghijklmnopqrstuvwxyz';
const _width = 5, _step = 36;
final _valid = RegExp(r'^[0-9a-z]*[1-9a-z]$');

/// A place between the places [before] and [after] in a list that is sorted
/// by text; empty means that nothing stands there. So putting a card
/// somewhere changes only this card, also when others sort at the same time.
String rankBetween(String before, String after) {
  final a = _valid.hasMatch(before) ? before : '';
  final b = _valid.hasMatch(after) && after.compareTo(a) > 0 ? after : '';
  if (a.isEmpty && b.isEmpty) return 'i';
  // At either end the places go on in even steps, so they stay short.
  if (b.isEmpty) {
    final next = _number(a) + _step;
    if (next < pow(36, _width)) return _text(next);
  } else if (a.isEmpty) {
    final next = _number(b) - _step;
    if (next > 0) return _text(next);
  }
  return _middle(a, b);
}

int _number(String rank) =>
    int.parse(rank.padRight(_width, '0').substring(0, _width), radix: 36);

String _text(int number) => number
    .toRadixString(36)
    .padLeft(_width, '0')
    .replaceFirst(RegExp(r'0+$'), '');

String _middle(String a, String b) {
  if (b.isNotEmpty) {
    var same = 0;
    while (same < b.length && (same < a.length ? a[same] : '0') == b[same]) {
      same++;
    }
    if (same > 0) {
      return b.substring(0, same) +
          _middle(same < a.length ? a.substring(same) : '', b.substring(same));
    }
  }
  final low = a.isEmpty ? 0 : _digits.indexOf(a[0]);
  final high = b.isEmpty ? _digits.length : _digits.indexOf(b[0]);
  if (high - low > 1) return _digits[(low + high) ~/ 2];
  if (b.length > 1) return b[0];
  return _digits[low] + _middle(a.isEmpty ? '' : a.substring(1), '');
}

/// In the order they were put in; the same place twice goes by id, so that
/// every device shows the same.
int byOrder(StoryCard a, StoryCard b) {
  final order = a.order.compareTo(b.order);
  return order != 0 ? order : a.id.compareTo(b.id);
}

/// The place in [cards], which are sorted, right after the card [after];
/// without it at the beginning. [moving] does not count.
String rankAfter(List<StoryCard> cards, String? after, {String? moving}) {
  final others = [
    for (final card in cards)
      if (card.id != moving) card,
  ];
  final index = after == null
      ? 0
      : others.indexWhere((card) => card.id == after) + 1;
  // Nobody knows it any more: the end.
  final at = after != null && index == 0 ? others.length : index;
  return rankBetween(
    at == 0 ? '' : others[at - 1].order,
    at < others.length ? others[at].order : '',
  );
}
