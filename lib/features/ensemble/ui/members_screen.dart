import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../accounts/ui/accounts_admin_screen.dart';
import '../../me/ui/widgets/page_list.dart';
import 'member_profile_screen.dart';

/// Everybody active in the ensemble, by name or role and filtered by task.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _search = TextEditingController();

  /// The chosen task, or null for everybody.
  String? _role;

  AppController get controller => widget.controller;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Everybody and the tasks that active [members] have, with their numbers.
  List<FilterOption<String?>> _filters(List<TheaterMember> members) {
    final counts = <String, int>{};
    for (final member in members) {
      for (final id in member.roleIds) {
        counts.update(id, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return [
      FilterOption(null, 'Alle', count: members.length),
      for (final role in controller.personRoles)
        if (role['id'] case final String id when counts[id] != null)
          FilterOption(id, textValue(role['name'], id), count: counts[id]),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Unser Ensemble'),
      actions: [
        if (controller.user?.isAdmin == true)
          IconButton(
            tooltip: 'Personen & Zugänge',
            onPressed: () =>
                openPage(context, AccountsAdminScreen(controller: controller)),
            icon: const Icon(Icons.manage_accounts_outlined),
          ),
      ],
    ),
    body: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) => LayoutBuilder(builder: _list),
    ),
  );

  Widget _list(BuildContext context, BoxConstraints constraints) {
    final active = [
      for (final m in controller.members)
        if (m.active) m,
    ];
    final filters = _filters(active);
    // A task that nobody has any more must not hide everybody.
    final role = filters.any((f) => f.value == _role) ? _role : null;
    final typed = _search.text.trim();
    final query = typed.toLowerCase();
    final members = [
      for (final m in active)
        if ((role == null || m.roleIds.contains(role)) &&
            '${m.name} ${controller.roleNames(m.roleIds)}'
                .toLowerCase()
                .contains(query))
          m,
    ];
    final side = pageSide(constraints.maxWidth);
    final inset = EdgeInsets.symmetric(horizontal: side);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: inset + const EdgeInsets.only(top: StageSpace.s),
            child: SearchField(
              controller: _search,
              hint: 'Name oder Rolle suchen',
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (filters.length > 2)
          SliverToBoxAdapter(
            child: FilterChips<String?>(
              scroll: true,
              padding: inset + const EdgeInsets.only(top: StageSpace.s),
              options: filters,
              selected: role,
              onSelected: (value) => setState(() => _role = value),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: StageSpace.l)),
        if (members.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.person_search_outlined,
              title: 'Niemand gefunden',
              message: query.isEmpty
                  ? 'Im Ensemble ist noch niemand eingetragen.'
                  : 'Zu „$typed“ passt kein Name und keine Rolle.',
            ),
          )
        else
          SliverRowSheet.builder(
            padding: inset,
            itemCount: members.length,
            itemBuilder: (context, i) => _member(members[i]),
          ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }

  // Without an own profile picture the initials stay; website photos are not used.
  Widget _member(TheaterMember member) {
    final roles = controller.roleNames(member.roleIds);
    return SheetRow(
      key: ValueKey('member-${member.id}'),
      leading: MemberAvatar(
        controller: controller,
        avatarId: member.avatarId,
        initials: member.initials,
      ),
      title: member.name,
      subtitle: roles.isEmpty ? null : roles,
      onTap: () => openPage(
        context,
        MemberProfileScreen(controller: controller, personId: member.id),
      ),
    );
  }
}
