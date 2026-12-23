import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../domain/casting.dart';
import 'casting_screen.dart';

/// Read-only list of a person's productions and duties, e.g. in the person
/// editor; each entry opens the production's casting.
class PersonProductions extends StatelessWidget {
  const PersonProductions({
    super.key,
    required this.controller,
    required this.credits,
  });
  final AppController controller;
  final List<ProductionCredit> credits;

  static List<ProductionCredit> creditsIn(
    AppController controller,
    int personId,
  ) => creditsOf(
    controller.productionRecords.map(ProductionCast.fromRecord),
    personId,
  );

  /// The titles in one line, for a collapsed row.
  static String summary(List<ProductionCredit> credits) => credits.isEmpty
      ? 'Noch in keiner Produktion besetzt'
      : credits.map((c) => c.production.title).join(' · ');

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (credits.isEmpty)
        const Text(
          'Rollen, Regie und Team vergibst du unter '
          '„Produktionen & Besetzung“.',
        ),
      for (final credit in credits)
        SheetRow(
          key: ValueKey('person-production-${credit.production.id}'),
          title: credit.production.title,
          subtitle: credit.duties.join(' · '),
          onTap: () => openPage(
            context,
            CastingScreen(
              controller: controller,
              productionId: credit.production.id,
            ),
          ),
        ),
    ],
  );
}
