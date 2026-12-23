import 'package:flutter/material.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/widgets/member_avatar.dart';

/// The avatar at the start of a person's row. Its initials do not grow with
/// very large text: they would no longer fit the circle.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.controller,
    required this.member,
  });
  final AppController controller;
  final TheaterMember member;
  @override
  Widget build(BuildContext context) {
    final avatar = MemberAvatar(
      controller: controller,
      avatarId: member.avatarId,
      initials: member.initials,
      radius: 20,
    );
    return StageText.isLarge(context)
        ? MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: avatar)
        : avatar;
  }
}
