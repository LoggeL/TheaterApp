import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../core/models.dart';
import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show ProductionCast;
import '../../../domain/story/wish_cast.dart';
import '../kit/story_builder.dart';
import '../story_desk.dart';

export '../../../domain/story/wish_cast.dart';

/// Reads who plays whom, with the members and the casting of the app where
/// they are known. Pages take a [WishCastBuilder], which keeps it up to date.
WishCast readWishCast(StoryDesk story, StoryBook book, {WishCast? before}) {
  final controller = story.controller;
  if (controller == null) return WishCast.of(book, before: before);
  final record = controller.productionRecords
      .where((p) => p['id'] == story.editor.productionId)
      .firstOrNull;
  return WishCast.of(
    book,
    members: controller.members,
    casting: record == null
        ? const {}
        : ProductionCast.fromRecord(record).casting,
    before: before,
  );
}

/// Who plays whom, read again after a change of the story ([book], from the
/// `StoryBuilder` around it), of the members or of the casting.
class WishCastBuilder extends StatefulWidget {
  const WishCastBuilder({
    super.key,
    required this.story,
    required this.book,
    required this.builder,
  });
  final StoryDesk story;
  final StoryBook book;
  final Widget Function(BuildContext context, WishCast cast) builder;

  @override
  State<WishCastBuilder> createState() => _WishCastBuilderState();
}

class _WishCastBuilderState extends State<WishCastBuilder> {
  late WishCast _cast = _read();
  int? _version;

  WishCast _read([WishCast? before]) {
    _version = widget.story.controller?.dataVersion;
    return readWishCast(widget.story, widget.book, before: before);
  }

  @override
  void initState() {
    super.initState();
    widget.story.controller?.addListener(_synced);
  }

  @override
  void didUpdateWidget(WishCastBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = widget.story.controller;
    final other = !identical(oldWidget.story.controller, controller);
    if (other) {
      oldWidget.story.controller?.removeListener(_synced);
      controller?.addListener(_synced);
    }
    if (other || !identical(oldWidget.book, widget.book)) {
      _cast = _read(_cast);
    }
  }

  @override
  void dispose() {
    widget.story.controller?.removeListener(_synced);
    super.dispose();
  }

  void _synced() {
    if (_version == widget.story.controller?.dataVersion) return;
    setState(() => _cast = _read(_cast));
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _cast);
}

/// What [CastOrigin] is called beside a name.
String castOriginLabel(CastOrigin origin) => switch (origin) {
  CastOrigin.cast => 'Besetzt',
  CastOrigin.wish || CastOrigin.guest => 'Wunsch',
  CastOrigin.script => 'Laut Rollenliste',
  CastOrigin.open => 'Offen',
};

/// Who plays a character, on one line: the face and the name, or that it is
/// open. The small one goes beside other text, the [large] one also says
/// whether that is a wish or settled. With [onTap] it is a button, usually
/// for `pickWishes`.
class PersonLabel extends StatelessWidget {
  const PersonLabel({
    super.key,
    required this.cast,
    this.controller,
    this.large = false,
    this.onTap,
  });
  final FigureCast cast;

  /// Loads the photo; without it there are initials.
  final AppController? controller;
  final bool large;
  final VoidCallback? onTap;

  String get _spoken {
    if (cast.isOpen) return 'Besetzung offen';
    final others = switch (cast.others) {
      0 => '',
      1 => ' und eine weitere Person',
      final n => ' und $n weitere Personen',
    };
    return '${castOriginLabel(cast.origin)}: ${cast.name}$others';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final open = cast.isOpen;
    final style = (large ? StageText.row : StageText.note).copyWith(
      color: open ? scheme.onSurfaceVariant : scheme.onSurface,
    );
    final name = open ? 'Offen' : cast.name;
    // Long names are cut off where a line has to stay one, not from the text
    // size on at which that would leave nothing of them.
    final wraps = StageText.isLarge(context);
    final gap = large ? StageSpace.m : StageSpace.s;
    final radius = large ? 18.0 : 12.0;
    final more = cast.others > 0 ? Text('+${cast.others}', style: quiet) : null;
    final origin = open || !large
        ? null
        : Text(castOriginLabel(cast.origin), style: quiet);
    Widget line = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PersonFace(
          name: cast.name,
          member: cast.member,
          controller: controller,
          radius: radius,
        ),
        SizedBox(width: gap),
        Flexible(
          child: WholeWords(
            texts: [
              (name, style),
              if (origin != null) (castOriginLabel(cast.origin), quiet),
            ],
            child: wraps
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        more == null ? name : '$name +${cast.others}',
                        style: style,
                      ),
                      ?origin,
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                      ),
                      if (more != null) ...[
                        const SizedBox(width: StageSpace.xs),
                        more,
                      ],
                      if (origin != null) ...[SizedBox(width: gap), origin],
                    ],
                  ),
          ),
        ),
        if (cast.isCast && !large) ...[
          const SizedBox(width: StageSpace.xs),
          Icon(Icons.check_rounded, size: 14, color: scheme.secondary),
        ],
      ],
    );
    line = ExcludeSemantics(child: line);
    if (onTap == null) return Semantics(label: _spoken, child: line);
    return Semantics(
      button: true,
      label: _spoken,
      hint: 'Wunschbesetzung ändern',
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
              child: line,
            ),
          ),
        ),
      ),
    );
  }
}

/// The face of a member, the initials of somebody outside the app, or an
/// empty place while there is no [name].
class PersonFace extends StatelessWidget {
  const PersonFace({
    super.key,
    required this.name,
    this.member,
    this.controller,
    this.radius = 18,
  });
  final String name;
  final TheaterMember? member;
  final AppController? controller;
  final double radius;

  static String _initialsOf(String name) => name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w.characters.first.toUpperCase())
      .join();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: radius * .78, height: 1);
    final controller = this.controller, member = this.member;
    final initials = member == null || member.initials.isEmpty
        ? _initialsOf(name)
        : member.initials;
    final Widget face;
    if (member != null && controller != null) {
      face = MemberAvatar(
        controller: controller,
        avatarId: member.avatarId,
        initials: initials,
        radius: radius,
      );
    } else {
      // An outline instead of a filled circle: not one of the members.
      face = SizedBox.square(
        dimension: radius * 2,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outline),
          ),
          child: Center(
            child: name.trim().isEmpty
                ? Icon(
                    Icons.person_outline_rounded,
                    size: radius * 1.1,
                    color: scheme.onSurfaceVariant,
                  )
                : MediaQuery.withNoTextScaling(
                    child: Text(
                      initials,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: DefaultTextStyle.merge(style: style, child: face),
    );
  }
}
