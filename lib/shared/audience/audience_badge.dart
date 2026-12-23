import 'package:flutter/material.dart';

import '../../core/app_controller.dart';

/// Small label showing who an item is addressed to.
class AudienceBadge extends StatelessWidget {
  const AudienceBadge({
    super.key,
    required this.controller,
    required this.roleIds,
    this.personIds = const [],
    this.productionIds = const [],
  });
  final AppController controller;
  final List<String> roleIds;
  final List<int> personIds;
  final List<String> productionIds;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        roleIds.isEmpty && personIds.isEmpty && productionIds.isEmpty
            ? Icons.groups_outlined
            : Icons.group_outlined,
        size: 16,
        color: Theme.of(context).colorScheme.outline,
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          controller.audienceLabel(roleIds, personIds, productionIds),
          style: Theme.of(context).textTheme.bodySmall,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}
