import '../../../core/app_controller.dart';
import 'production.dart';

/// The play that matters most to the person: the newest active one they
/// belong to, else the newest active one. Null without an active play.
Production? currentProduction(AppController controller) {
  final active = controller.activeProductions;
  final personId = controller.user?.personId;
  final own = personId == null
      ? null
      : active.where((p) => p.ensemble.contains(personId)).firstOrNull;
  return own ?? active.firstOrNull;
}
