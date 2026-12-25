import '../../domain/script_source.dart';
import '../line_look.dart';

/// What is offered at the line being written.
sealed class LineMenu {
  const LineMenu();
}

/// A menu the arrow keys walk through and Enter chooses from.
sealed class ChoiceMenu<T> extends LineMenu {
  const ChoiceMenu(this.items, this.marked, {this.query = ''});
  final List<T> items;

  /// Index of the item Enter takes.
  final int marked;
  final String query;

  ChoiceMenu<T> mark(int index);
}

/// One thing a line can become; a new scene when [kind] is null.
class KindChoice {
  const KindChoice(this.kind);
  final BlockKind? kind;
  String get label => kind?.label ?? 'Szene';
  String get hint => kind?.hint ?? 'Hier beginnt eine neue Szene';

  static final all = [
    for (final kind in lineKinds) KindChoice(kind),
    const KindChoice(null),
  ];

  /// Other words people type for it.
  static const _also = {
    BlockKind.dialogue: ['dialog', 'sprechtext', 'rolle'],
    BlockKind.direction: ['regieanweisung', 'anweisung'],
    BlockKind.lighting: ['blackout', 'beleuchtung'],
    BlockKind.audio: ['sound', 'einspieler', 'musik', 'geräusch'],
    BlockKind.technical: ['umbau', 'vorhang', 'effekt'],
    BlockKind.props: ['requisiten'],
  };

  bool matches(String query) {
    final wanted = query.toLowerCase();
    return label.toLowerCase().startsWith(wanted) ||
        (_also[kind] ?? const []).any((word) => word.startsWith(wanted));
  }
}

/// After „/“ at the start of a line.
class KindMenu extends ChoiceMenu<KindChoice> {
  const KindMenu(super.items, super.marked, {super.query});
  @override
  KindMenu mark(int index) => KindMenu(items, index, query: query);
}

/// A role of the script, or a [name] nobody has yet.
class RoleChoice {
  const RoleChoice(this.name, {this.role, this.speaking = false})
    : direction = false;

  /// What was written is no name: it becomes a direction.
  const RoleChoice.direction(this.name)
    : role = null,
      speaking = false,
      direction = true;
  final String name;
  final bool direction;
  final SourceRole? role;

  /// Speaks the line already.
  final bool speaking;
}

/// While the name of the speaker is written.
class RoleMenu extends ChoiceMenu<RoleChoice> {
  const RoleMenu(super.items, super.marked, {super.query});
  @override
  RoleMenu mark(int index) => RoleMenu(items, index, query: query);
}

/// A colon would make this role the speaker.
class RoleHint extends LineMenu {
  const RoleHint(this.name);
  final String name;
}
