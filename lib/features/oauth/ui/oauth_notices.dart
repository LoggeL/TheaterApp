import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';
import '../state/oauth_sign_in.dart';

/// On the pages before the sign-in: what it is for.
class OAuthSignInNotice extends StatelessWidget {
  const OAuthSignInNotice(this.signIn, {super.key});
  final OAuthSignIn signIn;

  @override
  Widget build(BuildContext context) {
    final site = signIn.request.siteName;
    return NoticeBar(
      site == null
          ? 'Eine andere Seite möchte wissen, wer du bist.'
          : 'Damit geht es weiter zu $site.',
      detail: 'Bevor etwas weitergegeben wird, fragt dich die App noch einmal.',
      icon: Icons.login,
    );
  }
}

/// For an account that is not approved: why it does not go on, and the way
/// back once the server has said where that is.
class OAuthWaitingNotice extends StatefulWidget {
  const OAuthWaitingNotice(this.signIn, {super.key});
  final OAuthSignIn signIn;

  @override
  State<OAuthWaitingNotice> createState() => _OAuthWaitingNoticeState();
}

class _OAuthWaitingNoticeState extends State<OAuthWaitingNotice> {
  @override
  void initState() {
    super.initState();
    // Not while the page is being built: it listens as well.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.signIn.check();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.signIn,
    builder: (context, _) {
      final signIn = widget.signIn, question = signIn.question;
      final site =
          question?.name ?? signIn.request.siteName ?? 'der anderen Seite';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeBar(
            'Zu $site geht es erst mit einem freigegebenen Zugang.',
            detail:
                'Sobald du ihn hast, geht es hier weiter. Du kannst auch '
                'zurückgehen und es später noch einmal versuchen.',
            icon: Icons.login,
          ),
          if (question != null)
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.s),
              child: OutlinedButton(
                onPressed: signIn.refuse,
                child: Text('Zurück zu $site'),
              ),
            ),
        ],
      );
    },
  );
}
