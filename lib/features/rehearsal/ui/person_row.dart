import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/widgets/member_avatar.dart';

/// The avatar at the start of a person's row.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.controller,
    required this.member,
  });
  final AppController controller;
  final TheaterMember member;
  @override
  Widget build(BuildContext context) => MemberAvatar(
    controller: controller,
    avatarId: member.avatarId,
    initials: member.initials,
    radius: 20,
  );
}
