import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import 'protected_image.dart';
import 'round_photo.dart';

class MemberAvatar extends StatelessWidget {
  const MemberAvatar({
    super.key,
    required this.controller,
    this.avatarId,
    required this.initials,
    this.radius = 22,
    this.alignment = Alignment.center,
  });
  final AppController controller;
  final String? avatarId;
  final String initials;
  final double radius;

  /// [Alignment.topCenter] keeps the face of a portrait photo in the circle.
  final Alignment alignment;

  Widget _initials(BuildContext context) {
    final text = Center(
      child: Text(
        initials,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    // The circle does not grow with the text.
    return StageText.isLarge(context)
        ? MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: text)
        : text;
  }

  @override
  Widget build(BuildContext context) {
    final diameter = radius * 2;
    final initials = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.secondaryContainer,
      ),
      child: _initials(context),
    );
    if (avatarId == null) {
      return SizedBox.square(dimension: diameter, child: initials);
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final size = (diameter * dpr).round().clamp(64, 256);
    return SizedBox.square(
      dimension: diameter,
      child: ProtectedImage(
        controller: controller,
        path: '/media/$avatarId',
        fallback: initials,
        builder: (context, bytes) {
          final round = roundPhoto(bytes, size: size, alignment: alignment);
          final photo = Image(
            image: round ?? ResizeImage(MemoryImage(bytes), width: size),
            fit: BoxFit.cover,
            alignment: alignment,
            width: diameter,
            height: diameter,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => initials,
          );
          return round == null ? ClipOval(child: photo) : photo;
        },
      ),
    );
  }
}
