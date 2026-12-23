import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

final _privacyPage = Uri.parse('https://theater-app.logge.top/privacy.html');

/// Hands the page to the browser; tests replace it.
@visibleForTesting
Future<bool> Function(Uri uri) privacyPageOpener = (uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Opens the privacy page, with [deletion] at the section about deleting the
/// account. Without a browser a dialog names the address and the contact.
Future<void> openPrivacyPage(
  BuildContext context, {
  bool deletion = false,
}) async {
  final uri = deletion
      ? _privacyPage.replace(fragment: 'konto-loeschen')
      : _privacyPage;
  try {
    if (await privacyPageOpener(uri)) return;
  } catch (_) {
    // Nothing takes the address: the dialog below keeps the contact in reach.
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(deletion ? 'Konto und Daten löschen' : 'Datenschutz'),
      content: SelectableText(
        '$uri\n\nFür Datenschutzfragen oder die Löschung deines Kontos und deiner Daten: kolpingtheaterramsen@gmail.com',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    ),
  );
}
