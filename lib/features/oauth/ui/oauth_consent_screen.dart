import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../auth/ui/auth_scaffold.dart';
import '../../me/ui/widgets/logout_button.dart';
import '../state/oauth_sign_in.dart';

/// Asks the member whether another site may know who they are. Nothing goes
/// there before they say so.
class OAuthConsentScreen extends StatefulWidget {
  const OAuthConsentScreen({super.key, required this.signIn});
  final OAuthSignIn signIn;

  @override
  State<OAuthConsentScreen> createState() => _OAuthConsentScreenState();
}

class _OAuthConsentScreenState extends State<OAuthConsentScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.signIn.check();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The controller for the name and picture of the member.
    listenable: Listenable.merge([widget.signIn, widget.signIn.controller]),
    builder: (context, _) {
      final signIn = widget.signIn;
      return AuthScaffold(
        panel: false,
        child: signIn.question != null
            ? _Question(signIn)
            : signIn.error != null
            ? _Refused(signIn)
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: StageSpace.xxl),
                child: Center(
                  child: CircularProgressIndicator.adaptive(
                    semanticsLabel: 'Anmeldung wird geprüft',
                  ),
                ),
              ),
      );
    },
  );
}

class _Question extends StatelessWidget {
  const _Question(this.signIn);
  final OAuthSignIn signIn;

  @override
  Widget build(BuildContext context) {
    final question = signIn.question!, controller = signIn.controller;
    final scheme = Theme.of(context).colorScheme, user = controller.user;
    // Signed out a moment ago; the sign-in takes over with the next frame.
    if (user == null) return const SizedBox.shrink();
    final title = 'Weiter zu ${question.name}?';
    final subtitle = 'Du bist danach auf ${question.host} angemeldet.';
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WholeWords(
          texts: [
            (title, textTheme.headlineLarge!),
            (subtitle, textTheme.bodyLarge!),
          ],
          child: AuthTitle(title, subtitle),
        ),
        const SizedBox(height: StageSpace.l),
        RowSheet(
          color: scheme.surface,
          children: [
            SheetRow(
              leading: MemberAvatar(
                controller: controller,
                avatarId: user.avatarId,
                initials: user.initials,
              ),
              strong: true,
              title: user.name,
              subtitle: user.email,
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: signIn.busy
                ? null
                : () => confirmLogout(context, controller),
            child: const Text('Anderes Konto verwenden'),
          ),
        ),
        const SizedBox(height: StageSpace.s),
        SectionHead('Das erfährt ${question.name}', top: 0),
        const _Shared(Icons.badge_outlined, 'Deinen Namen'),
        const _Shared(Icons.account_circle_outlined, 'Dein Profilbild'),
        if (question.scopes.contains('runner_sync'))
          const _Shared(
            Icons.directions_run,
            'Deine Figuren aus dem Bühnenlauf',
            'Das Spiel darf deine Figuren 90 Tage lang automatisch abgleichen. '
                'Dein Name und dein Bild werden nur bei der Anmeldung abgerufen.',
          )
        else if (question.scopes.contains('runner'))
          const _Shared(
            Icons.directions_run,
            'Deine Figuren aus dem Bühnenlauf',
            'Auch deine Kulissen, Hindernisse und Effekte',
          ),
        const SizedBox(height: StageSpace.s),
        Text(
          'Dazu kommt nur eine Kennung, an der dich ${question.name} '
          'wiedererkennt. Passwort, E-Mail-Adresse und alles andere bleiben '
          'hier.',
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (signIn.error case final error?) AuthNotice(userMessage(error)),
        const SizedBox(height: StageSpace.l),
        FilledButton(
          onPressed: signIn.busy ? null : signIn.confirm,
          child: BusyLabel('Weiter zu ${question.name}', busy: signIn.busy),
        ),
        const SizedBox(height: StageSpace.s),
        TextButton(
          onPressed: signIn.busy ? null : signIn.refuse,
          child: const Text('Abbrechen'),
        ),
      ],
    );
  }
}

/// One thing the site gets.
class _Shared extends StatelessWidget {
  const _Shared(this.icon, this.text, [this.detail]);
  final IconData icon;
  final String text;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: StageSpace.xs + 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: StageText.row),
                  if (detail != null)
                    Text(
                      detail!,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The request leads nowhere: an unknown site, a broken link or no answer.
/// There is no button back, as nobody has vouched for the address.
class _Refused extends StatelessWidget {
  const _Refused(this.signIn);
  final OAuthSignIn signIn;

  @override
  Widget build(BuildContext context) {
    final error = signIn.error!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthTitle('Das hat nicht geklappt', userMessage(error)),
        const SizedBox(height: StageSpace.xl),
        if (error is ApiException && error.retryable) ...[
          FilledButton(
            onPressed: signIn.check,
            child: const Text('Erneut versuchen'),
          ),
          const SizedBox(height: StageSpace.s),
        ],
        OutlinedButton(
          onPressed: signIn.stay,
          child: const Text('${Brand.name} öffnen'),
        ),
      ],
    );
  }
}
