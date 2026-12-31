import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../../../shared/widgets.dart';
import 'auth_scaffold.dart';
import 'bot_trap.dart';

/// A short knowledge question before the first sign-in or registration on a
/// device. The server checks the answer; a correct one leads to the sign-in.
class BotCheckScreen extends StatefulWidget {
  const BotCheckScreen({super.key, required this.controller, this.notice});
  final AppController controller;

  /// What the sign-in is for, when it is not for the app itself.
  final Widget? notice;

  /// Wrong answers before the screen asks for a short break.
  static const freeAttempts = 3;

  /// A robot pulled off the stage with the hook; decoration only.
  static const art = 'assets/auth/no_bots.webp';

  /// The picture's height for the room left above the keyboard. It shrinks
  /// first and gives way below a readable size, so the question and the
  /// answer field stay visible (keyboard open, landscape).
  static double artHeight(double room) {
    final height = ((room - 480) * 0.6).clamp(0.0, 180.0);
    return height < 80 ? 0 : height;
  }

  @override
  State<BotCheckScreen> createState() => _BotCheckScreenState();
}

class _BotCheckScreenState extends State<BotCheckScreen> {
  final _answer = TextEditingController();
  final _focus = FocusNode();
  // Restarted when the question appears; wrong answers do not restart it.
  BotTrap? _trap;
  BotCheckQuestion? _question;
  bool _loading = true, _busy = false;
  String? _loadError, _error;
  int _wrong = 0, _wait = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _trap?.dispose();
    _answer.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      // Null: the server does not ask; the sign-in replaces this screen.
      final question = await widget.controller.loadBotCheckQuestion();
      if (mounted) {
        setState(() {
          _question = question;
          _trap ??= BotTrap(() => widget.controller.now);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _loadError = e is ApiException
              ? e.message
              : 'Die Frage konnte gerade nicht geladen werden.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pause(int seconds) {
    _ticker?.cancel();
    setState(() => _wait = seconds);
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _wait--);
      if (_wait <= 0) {
        timer.cancel();
        _focus.requestFocus();
      }
    });
  }

  Future<void> _submit() async {
    if (_busy || _wait > 0) return;
    if (_answer.text.trim().isEmpty) {
      setState(() => _error = 'Bitte gib eine Antwort ein.');
      _focus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.answerBotCheck(
        _answer.text,
        trap: _trap?.report(),
      );
      // The session gate now shows the sign-in.
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'bot_check_wrong') {
        _wrong++;
        _error = e.message;
        if (_wrong >= BotCheckScreen.freeAttempts) {
          _pause(min(30, 5 * (_wrong - BotCheckScreen.freeAttempts + 1)));
        }
      } else if (e.code == 'rate_limited') {
        _error = e.message;
        _pause(60);
      } else {
        _error = e.message;
      }
      _answer.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _answer.text.length,
      );
      // Toggling the field (e.g. read-only) would lose the web keyboard.
      if (_wait == 0 && !_focus.hasFocus) _focus.requestFocus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _content(BuildContext context) {
    final question = _question;
    if (_loading || (question == null && _loadError == null)) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: StageSpace.xxl),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      ];
    }
    if (question == null) {
      return [
        AuthNotice(_loadError!),
        const SizedBox(height: StageSpace.l),
        FilledButton(onPressed: _load, child: const Text('Erneut versuchen')),
      ];
    }
    return [
      Semantics(
        header: true,
        child: Text(
          question.question,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      const SizedBox(height: StageSpace.l),
      TextField(
        key: const ValueKey('bot-check-answer'),
        controller: _answer,
        focusNode: _focus,
        autofocus: true,
        maxLength: 100,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'Deine Antwort',
          helperText: question.hint.isEmpty ? null : question.hint,
          counterText: '',
        ),
        onChanged: (_) {
          if (_error != null && _wait == 0) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      if (_trap case final trap?) BotTrapField(trap),
      if (_error case final error?) AuthNotice(error),
      if (_wait > 0)
        const AuthNotice(
          'Kurze Pause nach mehreren Versuchen. Danach kannst du es noch '
          'einmal probieren.',
          error: false,
          icon: Icons.hourglass_top,
        ),
      const SizedBox(height: StageSpace.l),
      FilledButton(
        onPressed: _busy || _wait > 0 ? null : _submit,
        child: BusyLabel(
          _wait > 0 ? 'Noch $_wait s warten' : 'Weiter',
          busy: _busy,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final room =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).vertical;
    final artHeight = BotCheckScreen.artHeight(room);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 470),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                StageSpace.xl,
                StageSpace.xl,
                StageSpace.xl,
                StageSpace.xl + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                const AuthBrand(organization: false),
                if (artHeight > 0) ...[
                  const SizedBox(height: StageSpace.xl),
                  _NoBotsArt(height: artHeight, shakes: _wrong),
                ],
                const SizedBox(height: StageSpace.xl),
                const AuthTitle(
                  'Bevor es losgeht',
                  'Kurze Frage, damit wir wissen, dass du kein Bot bist.',
                ),
                if (widget.notice case final notice?) ...[
                  const SizedBox(height: StageSpace.l),
                  notice,
                ],
                const SizedBox(height: StageSpace.xl),
                ..._content(context),
                const SizedBox(height: StageSpace.xl),
                const PrivacyLinks(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The picture above the question. It shakes its head after each wrong
/// answer, unless animations are turned off.
class _NoBotsArt extends StatefulWidget {
  const _NoBotsArt({required this.height, required this.shakes});
  final double height;

  /// Grows with each wrong answer.
  final int shakes;

  @override
  State<_NoBotsArt> createState() => _NoBotsArtState();
}

class _NoBotsArtState extends State<_NoBotsArt>
    with SingleTickerProviderStateMixin {
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didUpdateWidget(covariant _NoBotsArt old) {
    super.didUpdateWidget(old);
    if (widget.shakes > old.shakes &&
        !MediaQuery.disableAnimationsOf(context)) {
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shake,
      builder: (context, child) {
        final t = _shake.value;
        return Transform.translate(
          offset: Offset(sin(t * pi * 6) * 8 * (1 - t), 0),
          child: child,
        );
      },
      child: SizedBox(
        height: widget.height,
        child: Image.asset(
          BotCheckScreen.art,
          key: const ValueKey('bot-check-art'),
          height: widget.height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          // The text above the question says what matters.
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
