import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../data/script_backend.dart';

/// Whether the account has agreed on this device that its scenes go to OpenAI
/// to be put in order. It goes with the account when that signs out.
class StructureConsent {
  const StructureConsent(this._account);
  final ScriptBackend? _account;

  static const key = 'script_structure_consent';

  /// Without storage it is asked every time.
  Future<bool> get isGiven async {
    try {
      return (await _account?.read(key))?['openai'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> give() async {
    try {
      await _account?.write(key, const {'openai': true});
    } catch (_) {
      // Then it is asked again the next time.
    }
  }
}

enum ConsentAnswer {
  agreed,

  /// Nothing leaves the device: one puts right oneself what is not clear.
  byHand,
}

/// Asks before the first text goes out; null when nothing is to happen. None
/// of the buttons has the focus, so that no stray Enter agrees.
Future<ConsentAnswer?> askStructureConsent(BuildContext context) =>
    showDialog<ConsentAnswer>(
      context: context,
      builder: (context) => AlertDialog(
        // Large letters need the room for whole words.
        insetPadding: StageText.isLarge(context)
            ? const EdgeInsets.all(StageSpace.l)
            : null,
        title: const Text('Szene gliedern lassen?'),
        scrollable: true,
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Zum Gliedern geht der Text dieser Szene an OpenAI (Codex). '
                'Kein Wort wird geändert.',
              ),
              const SizedBox(height: StageSpace.m),
              Text(
                'Dazu gehen die Namen der Rollen. Titel, Notizen und '
                'Besetzung bleiben hier. Gefragt wirst du nur beim ersten '
                'Mal.',
                style: StageText.note.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actionsOverflowButtonSpacing: StageSpace.xs,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ConsentAnswer.byHand),
            child: const Text('Selbst zuordnen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ConsentAnswer.agreed),
            child: const Text('Einverstanden'),
          ),
        ],
      ),
    );
