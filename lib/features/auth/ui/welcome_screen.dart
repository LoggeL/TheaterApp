import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../app/platform/pwa_install_card.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../../../shared/widgets.dart';
import 'auth_scaffold.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _form = GlobalKey<FormState>();
  late final _server = TextEditingController(
    text: widget.controller.apiBaseUrl.isNotEmpty
        ? widget.controller.apiBaseUrl
        : Brand.apiUrl,
  );
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true, _working = false, _showLogin = false;
  String? _error;
  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.controller.login(
        email: _email.text.trim(),
        password: _password.text,
        baseUrl: _server.text.trim(),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _demo() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.controller.startDemo();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(StageSpace.xl),
            children: [
              const AuthBrand(),
              const SizedBox(height: StageSpace.xl),
              Container(
                constraints: BoxConstraints(minHeight: _showLogin ? 120 : 240),
                decoration: const BoxDecoration(
                  color: StageTheme.ink,
                  borderRadius: StageRadius.spotlightAll,
                ),
                child: Stack(
                  alignment: Alignment.bottomLeft,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(painter: _SpotlightPainter()),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(StageSpace.xl),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _showLogin ? 'Anmelden' : 'Kolpingtheater\nRamsen',
                          style: _showLogin
                              ? StageText.detail.copyWith(color: Colors.white)
                              : StageText.page.copyWith(
                                  fontSize: 38,
                                  height: 1.08,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StageSpace.xl),
              AuthTitle(
                Brand.name,
                _showLogin
                    ? 'Melde dich mit deinem bestehenden Theaterkonto an.'
                    : 'Termine, Drehbücher und Mitteilungen.',
              ),
              const SizedBox(height: StageSpace.xl),
              if (_showLogin)
                Form(
                  key: _form,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Adresse eures Servers',
                          hintText: 'https://proben.example.de',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                        validator: (value) {
                          try {
                            ApiClient.normalizeBaseUrl(value ?? '');
                            return null;
                          } on ApiException catch (e) {
                            return e.message;
                          }
                        },
                      ),
                      const SizedBox(height: StageSpace.l),
                      AutofillGroup(
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [
                                AutofillHints.username,
                                AutofillHints.email,
                              ],
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'E-Mail',
                                prefixIcon: Icon(Icons.alternate_email),
                              ),
                              validator: (v) => v != null && v.contains('@')
                                  ? null
                                  : 'Bitte deine E-Mail eingeben.',
                            ),
                            const SizedBox(height: StageSpace.l),
                            TextFormField(
                              controller: _password,
                              obscureText: _obscure,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) =>
                                  _working ? null : _login(),
                              decoration: InputDecoration(
                                labelText: 'Passwort',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _obscure
                                      ? 'Passwort anzeigen'
                                      : 'Passwort verbergen',
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (v) => v == null || v.isEmpty
                                  ? 'Bitte dein Passwort eingeben.'
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: StageSpace.l),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _working ? null : _login,
                          child: Text(
                            _working ? 'Anmeldung läuft …' : 'Anmelden',
                          ),
                        ),
                      ),
                      const SizedBox(height: StageSpace.s),
                      Text(
                        'Dein Konto legt die Theaterleitung an. Wende dich auch bei einem vergessenen Passwort an sie.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => setState(() => _showLogin = true),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Mit Theaterkonto anmelden'),
                  ),
                ),
              if (_error ?? widget.controller.error case final error?)
                AuthNotice(error),
              const SizedBox(height: StageSpace.m),
              OutlinedButton.icon(
                onPressed: _working ? null : _demo,
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('App mit Beispieldaten ausprobieren'),
              ),
              const SizedBox(height: StageSpace.l),
              Text(
                'Die Demo arbeitet lokal mit erfundenen Terminen und Texten.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const PwaInstallCard(),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Two beams of light, cut to the corners of the panel as shapes: a clip
/// would need a layer of its own.
class _SpotlightPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final panel = Path()
      ..addRRect(StageRadius.spotlightAll.toRRect(Offset.zero & size));
    Path beam(double top, double left, double right) => Path.combine(
      PathOperation.intersect,
      panel,
      Path()
        ..moveTo(size.width * top, -20)
        ..lineTo(size.width * left, size.height)
        ..lineTo(size.width * right, size.height)
        ..close(),
    );
    final paint = Paint()..color = const Color(0x618C492E);
    canvas.drawPath(beam(.73, .16, 1.2), paint);
    paint.color = const Color(0x21FFB57D);
    canvas.drawPath(beam(.76, .4, 1.03), paint);
    paint.color = const Color(0xFFFFBF87);
    canvas.drawCircle(Offset(size.width * .75, 25), 12, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
