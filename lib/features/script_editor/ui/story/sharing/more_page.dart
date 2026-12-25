import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import 'sharing_frame.dart';

/// What is rarely needed about sharing a published play: whether all who edit
/// scripts write along in it.
class MorePage extends StatefulWidget {
  const MorePage({
    super.key,
    required this.shares,
    required this.open,
    required this.onRefused,
    required this.onClose,
  });
  final StoryShares shares;

  /// Opens the working copy, or closes it again.
  final Future<void> Function(bool open) open;
  final void Function(String message) onRefused;
  final VoidCallback onClose;

  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> with SharingPage {
  @override
  void refused(String message) => widget.onRefused(message);

  void _leave() => leave(widget.onClose, written: false);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: SharingFrame(
      title: 'Mehr',
      onBack: busy ? null : _leave,
      child: ListView(
        controller: scroll,
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          ...problem(),
          RowSheet(
            children: [
              SwitchRow(
                tileKey: const ValueKey('share-copy-open'),
                icon: Icons.edit_note_rounded,
                title: 'Arbeitsfassung öffnen',
                subtitle:
                    'Alle, die Drehbücher bearbeiten dürfen, sehen und ändern '
                    'dann auch Unveröffentlichtes.',
                value: widget.shares.copyIsOpen ?? false,
                onChanged: busy ? null : (on) => run(() => widget.open(on)),
                first: true,
                last: true,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
