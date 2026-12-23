import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/widgets.dart';

/// The picture of whoever wrote a message, with a dot while it is unread.
/// Without a known author an envelope: an icon, because the matching
/// character is missing in the app's font.
class MessageAuthor extends StatelessWidget {
  const MessageAuthor({
    super.key,
    required this.controller,
    required this.author,
    this.unread = false,
  });
  final AppController controller;
  final TheaterMember? author;
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final picture = switch (author) {
      null => Semantics(
        label: 'Mitteilung',
        child: const IconBlock(Icons.mail_outline),
      ),
      // The name stands beside it.
      final author => ExcludeSemantics(
        child: MemberAvatar(
          controller: controller,
          avatarId: author.avatarId,
          initials: author.initials,
        ),
      ),
    };
    if (!unread) return picture;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        picture,
        const PositionedDirectional(
          top: -1,
          end: -1,
          child: Icon(
            Icons.circle,
            size: 13,
            color: StageTheme.orange,
            semanticLabel: 'Ungelesen',
          ),
        ),
      ],
    );
  }
}
