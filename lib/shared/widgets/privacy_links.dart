import 'package:flutter/material.dart';

import '../../core/app_version.dart';
import '../privacy_page.dart';

class PrivacyLinks extends StatelessWidget {
  const PrivacyLinks({super.key, this.showVersion = true});

  /// The sign-in footers show the version; „Ich“ has its own footer.
  final bool showVersion;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: () => openPrivacyPage(context),
            child: const Text('Datenschutz'),
          ),
          TextButton(
            onPressed: () => openPrivacyPage(context, deletion: true),
            child: const Text('Konto und Daten löschen'),
          ),
        ],
      ),
      if (showVersion)
        Text(
          appVersionLabel,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
    ],
  );
}
