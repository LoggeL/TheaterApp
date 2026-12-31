import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../shared/widgets.dart';

/// Shared, scrollable entry to the app, including verification and approval.
/// Large text keeps the single-column layout even on a wide window.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.child, this.panel = true});
  final Widget child;

  /// The welcome of the ensemble beside [child] on a wide window.
  final bool panel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The form scrolls on below the home indicator instead of ending there.
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                panel &&
                constraints.maxWidth >= 960 &&
                MediaQuery.textScalerOf(context).scale(16) <= 22;
            final compact = constraints.maxWidth < 400;
            final form = Material(
              color: dark ? StageTheme.inkCard : Colors.white,
              borderRadius: StageRadius.spotlightAll,
              child: Padding(
                padding: EdgeInsets.all(
                  compact ? StageSpace.l + StageSpace.xs : StageSpace.xxl,
                ),
                child: child,
              ),
            );
            final margin = compact ? StageSpace.l : StageSpace.xl;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                margin,
                margin,
                margin,
                margin + bottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 2 * margin - bottom)
                      .clamp(0, double.infinity),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1040 : 496),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Expanded(child: _EnsemblePanel()),
                              const SizedBox(width: StageSpace.xl),
                              Expanded(child: form),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Padding(
                                padding: EdgeInsets.fromLTRB(
                                  StageSpace.xs,
                                  StageSpace.xs,
                                  StageSpace.xs,
                                  StageSpace.xl,
                                ),
                                child: AuthBrand(),
                              ),
                              form,
                            ],
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// What a screen of the sign-in is about: title and a quiet line below.
class AuthTitle extends StatelessWidget {
  const AuthTitle(this.title, this.text, {super.key});
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineLarge,
            // Enlarged further, a word would no longer fit on a phone.
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.5),
          ),
        ),
        const SizedBox(height: StageSpace.s),
        Text(
          text,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// An error or an answer of the app above the button it belongs to. Screen
/// readers announce it once it appears.
class AuthNotice extends StatelessWidget {
  const AuthNotice(
    this.text, {
    super.key,
    this.error = true,
    this.icon,
    this.padding = const EdgeInsets.only(top: StageSpace.m),
  });
  final String text;
  final bool error;
  final IconData? icon;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: MergeSemantics(
      child: Semantics(
        liveRegion: true,
        child: NoticeBar(
          text,
          icon: icon ?? (error ? Icons.error_outline : Icons.info_outline),
          tone: error ? NoticeTone.error : NoticeTone.accent,
        ),
      ),
    ),
  );
}

/// The label of a button, or a circle while it works.
class BusyLabel extends StatelessWidget {
  const BusyLabel(this.label, {super.key, required this.busy});
  final String label;
  final bool busy;

  @override
  Widget build(BuildContext context) => busy
      ? const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Text(label);
}

class AuthBrand extends StatelessWidget {
  const AuthBrand({super.key, this.onDark = false, this.organization = true});
  final bool onDark;

  /// Off above the question before the first sign-in: the name of the
  /// theater could answer it.
  final bool organization;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BrandLogo(size: 44),
      const SizedBox(width: StageSpace.m),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Brand.name,
              style: StageText.spotlight.copyWith(
                color: onDark ? Colors.white : null,
              ),
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.5),
            ),
            if (organization)
              Text(
                Brand.organization,
                style: StageText.note.copyWith(
                  color: onDark
                      ? SpotlightCard.muted
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _EnsemblePanel extends StatelessWidget {
  const _EnsemblePanel();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(StageSpace.xxl),
    decoration: const BoxDecoration(
      color: StageTheme.ink,
      borderRadius: StageRadius.spotlightAll,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AuthBrand(onDark: true),
        const SizedBox(height: 2 * StageSpace.xxl),
        Container(width: 42, height: 4, color: StageTheme.onInkAccent),
        const SizedBox(height: StageSpace.xl),
        const Text(
          'Alles für deine\nnächste Probe.',
          style: TextStyle(
            color: Colors.white,
            fontSize: 42,
            fontWeight: FontWeight.w900,
            height: 1.1,
            letterSpacing: -1.4,
          ),
        ),
        const SizedBox(height: StageSpace.l),
        Text(
          'Termine abstimmen, Texte lernen und mit dem Ensemble in Verbindung bleiben.',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: SpotlightCard.muted),
        ),
        const SizedBox(height: StageSpace.xxl),
        for (final (icon, title) in [
          (Icons.calendar_today_outlined, 'Dein Probenplan'),
          (Icons.menu_book_outlined, 'Deine Drehbücher'),
          (Icons.forum_outlined, 'Dein Ensemble'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: StageSpace.m),
            child: Row(
              children: [
                Icon(icon, size: 20, color: StageTheme.onInkAccent),
                const SizedBox(width: StageSpace.m),
                Expanded(
                  child: Text(
                    title,
                    style: StageText.row.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
