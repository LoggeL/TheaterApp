import 'package:flutter/material.dart';

import '../../app/theme/stage_theme.dart';
import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import '../feedback.dart';
import '../format.dart';
import '../layout/breakpoints.dart';
import 'admin_page.dart';
import 'bottom_action_bar.dart';
import 'page_header.dart';
import 'row_sheet.dart';

/// Something that keeps an editor from being saved: what to show, and where
/// a tap on it leads.
class EditorGap {
  const EditorGap(this.text, {this.field, this.focus});

  /// The name of a missing field ("Titel") or a whole problem ("Ende liegt
  /// vor dem Beginn").
  final String text;

  /// Key of the field to scroll to, and its focus node.
  final GlobalKey? field;
  final FocusNode? focus;

  void _show() {
    final target = field?.currentContext ?? focus?.context;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .2,
        duration: const Duration(milliseconds: 200),
      );
    }
    focus?.requestFocus();
  }
}

/// What an editor currently holds; decides what the bar of [EditorPage]
/// says and whether saving is possible.
class EditorStatus {
  const EditorStatus({
    required this.dirty,
    this.isNew = false,
    this.saving = false,
    this.sends = false,
    this.missing,
    this.problem,
    this.error,
  });

  /// There is unsaved input: leaving asks first.
  final bool dirty;

  /// Creating instead of editing: may be saved without further input.
  final bool isNew;
  final bool saving;

  /// The input goes out to people instead of being saved.
  final bool sends;

  /// The first empty required field.
  final EditorGap? missing;

  /// The first invalid input.
  final EditorGap? problem;

  /// The server's refusal of the last attempt, readable for members.
  final String? error;

  bool get canSave =>
      !saving && missing == null && problem == null && (dirty || isNew);

  EditorGap? get _gap => saving ? null : problem ?? missing;

  String get _text => saving
      ? sends
            ? 'Wird gesendet …'
            : 'Wird gespeichert …'
      : problem != null
      ? problem!.text
      : missing != null
      ? 'Noch fehlt: ${missing!.text}'
      : error ??
            (sends
                ? 'Bereit zum Senden'
                : dirty
                ? 'Ungespeicherte Änderungen'
                : isNew
                ? 'Bereit zum Speichern'
                : 'Keine Änderungen');

  String? get _detail => _gap == null || (_gap!.field ?? _gap!.focus) == null
      ? null
      : 'Antippen springt zum Feld';

  IconData? get _icon => saving
      ? Icons.hourglass_empty
      : problem != null || error != null && missing == null
      ? Icons.error_outline
      : null;
}

/// The frame of every editor: required fields first, then [EditorDetails],
/// the dangerous last, and the save bar that stays above the keyboard.
/// Leaving with unsaved input asks first.
///
/// While typing only the bar is built again: it follows [listenable], e.g.
/// `Listenable.merge` of the text controllers. Other changes come with a
/// `setState` of the editor.
class EditorPage extends StatelessWidget {
  const EditorPage({
    super.key,
    required this.controller,
    required this.title,
    this.permission,
    this.allowed,
    this.actions,
    this.listenable,
    required this.status,
    required this.saveLabel,
    this.informs,
    this.saveKey,
    required this.onSave,
    required this.children,
    this.aside,
    this.scrollController,
  });
  final AppController controller;
  final String title;

  /// See [AdminScaffold.permission] and [AdminScaffold.allowed].
  final String? permission;
  final bool? allowed;
  final List<Widget>? actions;
  final Listenable? listenable;
  final EditorStatus Function() status;

  /// E.g. "Termin speichern".
  final String saveLabel;

  /// How many people get a push once this is saved. The button says so, as
  /// nothing else asks; it keeps [saveLabel] as long as there are none.
  final int Function()? informs;
  final Key? saveKey;

  /// Called only while [EditorStatus.canSave]; closing the page afterwards
  /// is up to the editor.
  final VoidCallback onSave;

  /// Fields and sections; see [EditorFields] for the usual distance.
  final List<Widget> Function(BuildContext context) children;

  /// State and dangerous actions: beside the fields on wide screens, below
  /// them otherwise.
  final List<Widget> Function(BuildContext context)? aside;
  final ScrollController? scrollController;

  static const double _asideWidth = 330;

  /// The button in the bar, whatever it says.
  static const save = ValueKey('editor-save');

  @override
  Widget build(BuildContext context) {
    final page = AdminScaffold(
      controller: controller,
      title: title,
      permission: permission,
      allowed: allowed,
      actions: actions,
      body: _body,
      bottomBar: _follow((_) => _bar(context, status())),
    );
    return _follow(
      (child) => DiscardGuard(dirty: status().dirty, child: child),
      child: page,
    );
  }

  Widget _follow(Widget Function(Widget child) builder, {Widget? child}) {
    final listenable = this.listenable;
    if (listenable == null) return builder(child ?? const SizedBox.shrink());
    return ListenableBuilder(
      listenable: listenable,
      builder: (_, child) => builder(child ?? const SizedBox.shrink()),
      child: child,
    );
  }

  /// The status of now: a second tap can come before the bar is drawn again.
  void _save() {
    if (status().canSave) onSave();
  }

  String _label(BuildContext context) {
    final people = informs?.call() ?? 0;
    if (people == 0) return saveLabel;
    // In large text the bar would take too much from the fields.
    return people > 1 && StageText.isLarge(context)
        ? 'Speichern und $people informieren'
        : 'Speichern und ${Fmt.count(people, 'Person', 'Personen')} informieren';
  }

  Widget _bar(BuildContext context, EditorStatus status) => BottomActionBar(
    message: status._text,
    detail: status._detail,
    icon: status._icon,
    onMessageTap: status._detail == null ? null : status._gap!._show,
    maxWidth: aside == null ? Breakpoints.readablePage : Breakpoints.widePage,
    action: FilledButton(
      key: saveKey ?? EditorPage.save,
      onPressed: status.canSave ? _save : null,
      child: Text(
        status.error != null && !status.saving
            ? 'Erneut versuchen'
            : _label(context),
        textAlign: TextAlign.center,
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final side = StageSpace.page(context);
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    // Every field exists all the time, so that the bar can jump to any.
    return SingleChildScrollView(
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(side, StageSpace.m, side, StageSpace.xxl),
      child: RepaintBoundary(
        // Only the width counts here: the keyboard does not lay out again.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                aside != null &&
                constraints.maxWidth >= Breakpoints.editorTwoColumn;
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: wide
                      ? Breakpoints.wideWidth
                      : Breakpoints.readableWidth,
                ),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: column(children(context))),
                          const SizedBox(width: StageSpace.xl),
                          SizedBox(
                            width: _asideWidth,
                            child: column(aside!(context)),
                          ),
                        ],
                      )
                    : column([
                        ...children(context),
                        if (aside != null) ...[
                          const SizedBox(height: StageSpace.xl),
                          ...aside!(context),
                        ],
                      ]),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Fields below each other in the usual distance, with an optional title.
class EditorFields extends StatelessWidget {
  const EditorFields({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null) SectionHead(title!),
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const SizedBox(height: StageSpace.m),
        child,
      ],
    ],
  );
}

/// The collapsed section „Weitere Angaben“ of an editor.
class EditorDetails extends StatelessWidget {
  const EditorDetails({
    super.key,
    this.title = 'Weitere Angaben',
    required this.children,
  });
  final String title;
  final List<EditorDetail> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHead(title),
      RowSheet(children: children),
    ],
  );
}

/// An optional setting as a collapsed row that shows its [value]; a tap
/// opens [child] below it.
class EditorDetail extends StatefulWidget {
  const EditorDetail({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.open = false,
    this.invalid = false,
    required this.child,
  });
  final IconData icon;
  final String title;

  /// The current setting in words, e.g. "Keine"; read when the row builds.
  final String Function() value;

  /// Open from the start, for a value that differs from the default.
  final bool open;

  /// Opens the row and marks it.
  final bool invalid;
  final Widget child;
  @override
  State<EditorDetail> createState() => _EditorDetailState();
}

class _EditorDetailState extends State<EditorDetail> {
  late bool _open = widget.open || widget.invalid;

  @override
  void didUpdateWidget(EditorDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.invalid && !oldWidget.invalid) _open = true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetRow(
          icon: widget.icon,
          title: widget.title,
          subtitle: widget.value(),
          subtitleColor: widget.invalid
              ? StageTheme.redTone.of(theme.brightness)
              : null,
          trailing: Icon(
            _open ? Icons.expand_less : Icons.expand_more,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          expanded: _open,
          onTap: () => setState(() => _open = !_open),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.m,
              StageSpace.xs,
              StageSpace.m,
              StageSpace.l,
            ),
            child: widget.child,
          ),
      ],
    );
  }
}
