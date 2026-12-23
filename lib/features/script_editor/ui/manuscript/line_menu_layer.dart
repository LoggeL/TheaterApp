import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../desk/line_menu.dart';
import '../desk/writing_desk.dart';
import '../../domain/script_source.dart';
import '../line_look.dart';
import 'manuscript_list.dart';

/// The menus beside the line being written: what kind it becomes, who speaks.
/// The caret stays in the line; the arrow keys and Enter work on the menu.
class LineMenuLayer extends StatefulWidget {
  const LineMenuLayer({
    super.key,
    required this.desk,
    required this.list,
    required this.rolesBelow,
  });
  final WritingDesk desk;
  final ManuscriptListController list;

  /// The roles are offered in the bar above the keyboard instead.
  final bool rolesBelow;

  @override
  State<LineMenuLayer> createState() => _LineMenuLayerState();
}

class _LineMenuLayerState extends State<LineMenuLayer> {
  static const _width = 300.0, _most = 320.0;
  WritingDesk get desk => widget.desk;
  ManuscriptListController get list => widget.list;
  bool get rolesBelow => widget.rolesBelow;

  /// Room above and below the line, as far as known.
  ({double above, double below})? _room;

  /// The line may have come with this very frame, or have moved.
  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final place = desk.place;
    final span = place == null ? null : list.span(place.row);
    final room = span == null
        ? null
        : (above: span.top, below: list.height - span.bottom);
    if (room != _room) setState(() => _room = room);
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([desk.menu, list.scroll]),
    builder: (context, _) {
      final menu = desk.menu.value;
      final Widget? content = switch (menu) {
        null => null,
        RoleMenu() || RoleHint() when rolesBelow => null,
        RoleHint(:final name) => _Hint(name: name),
        KindMenu() => _Choices<KindChoice>(
          menu: menu,
          desk: desk,
          item: (choice) => (
            icon: choice.kind?.icon ?? Icons.movie_creation_outlined,
            color: choice.kind?.color ?? StageTheme.orange,
            title: choice.label,
            note: choice.hint,
          ),
        ),
        RoleMenu(:final items, :final query) when items.isEmpty =>
          query.isEmpty ? const _FirstHint() : null,
        RoleMenu() => _Choices<RoleChoice>(
          menu: menu,
          desk: desk,
          item: (choice) => choice.direction
              ? (
                  icon: BlockKind.direction.icon,
                  color: BlockKind.direction.color,
                  title: 'Regieanweisung',
                  note: 'Hier spricht niemand',
                )
              : (
                  icon: choice.role == null
                      ? Icons.person_add_alt_1_outlined
                      : choice.speaking
                      ? Icons.check_rounded
                      : null,
                  color: StageTheme.orange,
                  title: choice.name,
                  note: choice.role == null ? 'Neue Rolle' : choice.role!.actor,
                ),
          onAdd: (choice) => choice.role == null
              ? null
              : () => desk.toggleSpeaker(choice.role!),
        ),
      };
      if (content == null || desk.place == null) return const SizedBox.shrink();
      _measure();
      final room = _room;
      final above = room != null && room.below < 260 && room.above > room.below;
      final height = room == null ? _most : (above ? room.above : room.below);
      final width = MediaQuery.sizeOf(context).width;
      return CompositedTransformFollower(
        link: desk.link,
        showWhenUnlinked: false,
        targetAnchor: above ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: above ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(-StageSpace.m, above ? -6 : 6),
        child: Align(
          alignment: above ? Alignment.bottomLeft : Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width < 360 ? width - 2 * StageSpace.l : _width,
              maxHeight: (height - 12).clamp(96.0, _most),
            ),
            child: content,
          ),
        ),
      );
    },
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.popupMenuTheme.color,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: .3),
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.controlAll,
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: .6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Beside the first line of a play, as long as nobody is there to offer.
class _FirstHint extends StatelessWidget {
  const _FirstHint();

  @override
  Widget build(BuildContext context) => _Frame(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(
        'Wer spricht? Name, dann Enter.\n'
        '„/“ für Regie, Licht und Ton.',
        style: StageText.note.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Frame(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text.rich(
          TextSpan(
            text: 'Doppelpunkt: ',
            children: [
              TextSpan(
                text: name,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const TextSpan(text: ' spricht'),
            ],
          ),
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

typedef _Item = ({IconData? icon, Color color, String title, String note});

class _Choices<T> extends StatefulWidget {
  const _Choices({
    required this.menu,
    required this.desk,
    required this.item,
    this.onAdd,
  });
  final ChoiceMenu<T> menu;
  final WritingDesk desk;
  final _Item Function(T choice) item;

  /// Adds a choice to those made already.
  final VoidCallback? Function(T choice)? onAdd;

  @override
  State<_Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T> extends State<_Choices<T>> {
  final _scroll = ScrollController();
  static const _height = 44.0;

  @override
  void didUpdateWidget(_Choices<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.menu.marked == oldWidget.menu.marked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
      final height = _height * (scale > 1 ? scale : 1);
      final top = widget.menu.marked * height;
      final position = _scroll.position;
      if (top < position.pixels) {
        _scroll.jumpTo(top);
      } else if (top + height > position.pixels + position.viewportDimension) {
        _scroll.jumpTo(
          (top + height - position.viewportDimension + 12).clamp(
            0,
            position.maxScrollExtent,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return _Frame(
      child: ListView.builder(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemExtent: _height * (scale > 1 ? scale : 1),
        itemCount: widget.menu.items.length,
        itemBuilder: (context, i) {
          final choice = widget.menu.items[i];
          final (:icon, :color, :title, :note) = widget.item(choice);
          final marked = i == widget.menu.marked;
          final tone = StageTheme.tintedLabel(
            color,
            theme.brightness,
            minimum: 3,
          ).foreground;
          final add = widget.onAdd?.call(choice);
          return Semantics(
            button: true,
            selected: marked,
            child: InkWell(
              canRequestFocus: false,
              onTap: () => widget.desk.choose(i),
              onHover: (over) {
                if (over) widget.desk.mark(i);
              },
              child: ColoredBox(
                color: marked
                    ? StageTheme.selectedTint(theme.brightness)
                    : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: icon == null
                            ? null
                            : Icon(icon, size: 18, color: tone),
                      ),
                      // The note gets what the name leaves.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: StageText.button.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: StageSpace.s),
                      Expanded(
                        child: Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (add != null)
                        Tooltip(
                          message: 'Spricht mit',
                          child: InkResponse(
                            canRequestFocus: false,
                            radius: 20,
                            onTap: add,
                            child: const SizedBox.square(
                              dimension: _height,
                              child: Icon(
                                Icons.group_add_outlined,
                                size: 18,
                                semanticLabel: 'Spricht mit',
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: StageSpace.m),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
