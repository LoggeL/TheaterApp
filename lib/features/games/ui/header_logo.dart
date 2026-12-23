import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/widgets/brand_logo.dart';
import 'open_games.dart';
import 'secret_tap.dart';

/// The logo in the app's header. Five quick taps open the ensemble's game;
/// otherwise it is the plain [BrandLogo]. The game loads from the first tap
/// on, so that it is there after the last.
class HeaderLogo extends StatelessWidget {
  const HeaderLogo({super.key, required this.controller, this.size = 32});
  final AppController controller;
  final double size;

  static const taps = 5;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => prepareGame(),
    child: SecretTap(
      taps: taps,
      onUnlocked: () => openStageRunner(context, controller),
      child: BrandLogo(size: size),
    ),
  );
}
