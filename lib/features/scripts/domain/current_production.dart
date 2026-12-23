import '../../../core/app_controller.dart';
import 'production.dart';

/// The play that matters most to the person: the newest active one they
/// belong to, else the newest active one. Null without an active play. One
/// still being written is no play yet.
Production? currentProduction(AppController controller) {
  final active = controller.activeProductions.where((p) => !p.scriptDraft);
  final personId = controller.user?.personId;
  final own = personId == null
      ? null
      : active.where((p) => p.ensemble.contains(personId)).firstOrNull;
  return own ?? active.firstOrNull;
}
