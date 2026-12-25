import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/navigation.dart';
import '../planning/ensemble_reading.dart';
import '../planning/ensemble_suggestions.dart';
import '../planning/ensemble_view.dart';
import '../workspace/tab_line.dart';
import '../workspace/workbench.dart';
import 'role_matrix.dart';

/// The play at a glance: which role speaks how much where, and who of the
/// ensemble is what in which scene.
Future<void> showOverview(BuildContext context, Workbench bench) {
  bench.insight.catchUp();
  return openPage<void>(
    context,
    _OverviewScreen(bench: bench),
    fullscreen: true,
  );
}

enum _Tab {
  roles('Rollen'),
  ensemble('Ensemble');

  const _Tab(this.label);
  final String label;
}

/// What was looked at last, to go on there after a look at the text.
class _Last {
  _Tab tab = _Tab.roles;
  bool byScene = false;
}

final _kept = Expando<_Last>();

class _OverviewScreen extends StatefulWidget {
  const _OverviewScreen({required this.bench});
  final Workbench bench;

  @override
  State<_OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<_OverviewScreen> {
  Workbench get _bench => widget.bench;
  late final _last = _kept[_bench] ??= _Last();
  late final _passed = PassedNames(
    _bench.controller,
    _bench.editor.productionId,
  );

  @override
  void dispose() {
    _passed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Übersicht'),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(49),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                // The label begins where the page does.
                horizontal: StageSpace.page(context) - 10,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TabLine(
                  height: 48,
                  tabs: [
                    for (final tab in _Tab.values) LineTab(tab, tab.label),
                  ],
                  chosen: _last.tab,
                  onChosen: (tab) => setState(() => _last.tab = tab),
                  all: 'Alle Reiter',
                ),
              ),
            ),
            const Divider(height: 1),
          ],
        ),
      ),
    ),
    body: SafeArea(
      top: false,
      bottom: false,
      child: EnsemblePlanBuilder(
        editor: _bench.editor,
        controller: _bench.controller,
        builder: (context, plan) => switch (_last.tab) {
          _Tab.roles => RoleMatrix(
            bench: _bench,
            present: {
              for (final scene in plan.scenes)
                scene.scene.id: {
                  for (final part in scene.parts)
                    if (part.lines == 0) part.role.id,
                },
            },
          ),
          _Tab.ensemble => EnsembleView(
            editor: _bench.editor,
            controller: _bench.controller,
            plan: plan,
            passed: _passed,
            byScene: _last.byScene,
            onByScene: (on) => setState(() => _last.byScene = on),
            onOpenBlock: _bench.openBlock,
            onOpenScene: _bench.openScene,
          ),
        },
      ),
    ),
  );
}
