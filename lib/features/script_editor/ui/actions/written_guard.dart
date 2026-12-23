import 'package:flutter/widgets.dart';

import '../../../../shared/feedback.dart';

/// Around a dialog with text fields. „Abbrechen“ gives up what was written;
/// Escape or a click beside the dialog asks first, for that happens by
/// accident.
class WrittenGuard extends StatefulWidget {
  const WrittenGuard({super.key, required this.fields, required this.child});
  final List<TextEditingController> fields;
  final Widget child;

  @override
  State<WrittenGuard> createState() => _WrittenGuardState();
}

class _WrittenGuardState extends State<WrittenGuard> {
  late final _before = [for (final field in widget.fields) field.text.trim()];

  bool get _written {
    for (final (i, field) in widget.fields.indexed) {
      if (field.text.trim() != _before[i]) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _before;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(widget.fields),
    builder: (context, child) => DiscardGuard(dirty: _written, child: child!),
    child: widget.child,
  );
}
