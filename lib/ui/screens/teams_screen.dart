import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/sync/sync_api.dart';
import '../../core/sync/sync_controller.dart';
import '../../core/sync/team_controller.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/formats.dart';
import '../widgets/kit.dart';
import '../widgets/side_panel.dart';
import '../widgets/text_prompt_dialog.dart';

typedef TeamDetail = ({WorkspaceDetail workspace, List<AuditEvent> activity});

/// The members and the activity of a workspace, straight from the server.
final teamDetailProvider = FutureProvider.autoDispose
    .family<TeamDetail, String>((ref, workspaceId) async {
      final sync = ref.watch(syncControllerProvider.notifier);
      final api = SyncApi(serverUrl: sync.serverUrl, token: sync.token);
      final (workspace, activity) = await (
        api.getWorkspace(workspaceId),
        api.auditEvents(workspaceId),
      ).wait;
      return (workspace: workspace, activity: activity);
    });

String _roleName(String role) => switch (role) {
  'owner' => 'Owner',
  'admin' => 'Admin',
  'member' => 'Member',
  _ => role,
};

class _RolePill extends StatelessWidget {
  const _RolePill(this.role);

  final String role;

  @override
  Widget build(BuildContext context) => Pill(
    _roleName(role),
    kind: role == 'owner' ? PillKind.ok : PillKind.plain,
  );
}

class TeamsScreen extends ConsumerStatefulWidget {
  const TeamsScreen({super.key});

  @override
  ConsumerState<TeamsScreen> createState() => _TeamsScreenState();
}

class _TeamsScreenState extends ConsumerState<TeamsScreen> {
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(teamControllerProvider).signedIn) {
        ref.read(teamControllerProvider.notifier).refreshWorkspaces();
      }
    });
  }

  Future<void> _create() async {
    final name = (await showTextPrompt(
      context,
      title: 'New workspace',
      label: 'Name',
      hint: 'Production',
      confirmLabel: 'Create',
      requireText: true,
    ))?.trim();
    if (name == null || name.isEmpty || !mounted) return;
    await ref.read(teamControllerProvider.notifier).createWorkspace(name);
  }

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(teamControllerProvider);
    final signedIn =
        ref.watch(syncControllerProvider).status == SyncStatus.signedIn;
    final workspaces = team.workspaces;
    final createButton = FilledButton.icon(
      onPressed: team.busy ? null : _create,
      icon: const Icon(Icons.add, size: 18),
      label: const Text('New workspace'),
    );

    return AppPage(
      title: 'Teams',
      sub: 'Shared hosts, keys and snippets, encrypted end to end',
      actions: [if (signedIn) createButton],
      slivers: [
        if (!signedIn)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyPage(
              icon: Icons.groups_outlined,
              title: 'Sign in to work as a team',
              message:
                  'With an account you can share hosts, keys and snippets '
                  'with other people. The server cannot read any of it.',
              action: FilledButton(
                onPressed: () {
                  ref.read(settingsPageProvider.notifier).state =
                      SettingsPage.account;
                  ref.read(appSectionProvider.notifier).state =
                      AppSection.settings;
                },
                child: const Text('Sign in'),
              ),
            ),
          )
        else ...[
          if (team.error case final error?)
            SliverPadding(
              padding: AppPage.padding(
                context,
              ).add(const EdgeInsets.only(bottom: 12)),
              sliver: SliverToBoxAdapter(
                child: Notice(error, kind: PillKind.bad),
              ),
            ),
          if (workspaces.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: team.busy
                  ? const Center(child: CircularProgressIndicator())
                  : EmptyPage(
                      icon: Icons.groups_outlined,
                      title: 'No teams yet',
                      message:
                          'Create a workspace and invite people. Everybody in '
                          'it sees the same hosts, keys, snippets and '
                          'tunnels, saved passwords included.',
                      action: createButton,
                    ),
            )
          else
            SliverPadding(
              padding: AppPage.padding(context),
              sliver: SliverList.separated(
                itemCount: workspaces.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final workspace = workspaces[index];
                  return _WorkspaceCard(
                    key: ValueKey(workspace.id),
                    summary: workspace,
                    active: team.activeWorkspaceId == workspace.id,
                    open: _open.contains(workspace.id),
                    onToggle: () => setState(() {
                      if (!_open.remove(workspace.id)) _open.add(workspace.id);
                    }),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard({
    super.key,
    required this.summary,
    required this.active,
    required this.open,
    required this.onToggle,
  });

  final WorkspaceSummary summary;
  final bool active;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final created = summary.createdAt;
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: active ? AppColors.hi : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: open,
            button: true,
            child: InkWell(
              onTap: onToggle,
              hoverColor: AppColors.surfaceAlt,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    const IconTile(Icons.groups_outlined),
                    const SizedBox(width: 13),
                    Expanded(
                      child: CardText(
                        summary.name,
                        '${plural(summary.memberCount, 'member')}, created '
                        '${created == null ? 'recently' : formatDay(created)}',
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (active) ...[
                      const Pill('In use', kind: PillKind.info),
                      const SizedBox(width: 6),
                    ],
                    _RolePill(summary.role),
                    const SizedBox(width: 10),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: Icon(
                        Icons.keyboard_arrow_down,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: _WorkspaceBody(id: summary.id, active: active),
            ),
          ],
        ],
      ),
    );
  }
}

class _WorkspaceBody extends ConsumerStatefulWidget {
  const _WorkspaceBody({required this.id, required this.active});

  final String id;
  final bool active;

  @override
  ConsumerState<_WorkspaceBody> createState() => _WorkspaceBodyState();
}

class _WorkspaceBodyState extends ConsumerState<_WorkspaceBody> {
  bool _syncing = false;

  TeamController get _team => ref.read(teamControllerProvider.notifier);

  /// Loads the members again, and the list for the number of members.
  Future<void> _reload() async {
    if (!mounted) return;
    ref.invalidate(teamDetailProvider(widget.id));
    // Refreshing clears the error, which still has to be read.
    if (ref.read(teamControllerProvider).error == null) {
      await _team.refreshWorkspaces();
    }
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await _team.syncWorkspace(widget.id);
    if (!mounted) return;
    setState(() => _syncing = false);
    await _reload();
  }

  Future<void> _invite() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _InviteDialog(workspaceId: widget.id),
    );
    if (added == true) await _reload();
  }

  Future<void> _changeKey(WorkspaceDetail workspace) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change the encryption key?'),
        content: const Text(
          'Everything in the workspace is encrypted again with a new key, and '
          'every member gets the new key. Do this after you removed somebody, '
          'so that their old key no longer opens anything.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change key'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final changed = await _team.rotateWorkspaceKey(
      widget.id,
      workspace.members,
    );
    if (!mounted) return;
    showMessage(
      context,
      changed ? 'The key was changed' : 'Could not change the key',
    );
    await _reload();
  }

  Future<void> _deleteWorkspace(WorkspaceDetail workspace) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Delete workspace?',
      message:
          'This deletes "${workspace.name}" and everything in it for all '
          'members. This cannot be undone.',
    );
    if (confirmed) await _team.deleteWorkspace(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(teamDetailProvider(widget.id));
    final detail = loaded.valueOrNull;
    if (loaded.hasError && !loaded.isLoading) {
      final error = loaded.error;
      return Notice(
        error is SyncApiException ? error.message : '$error',
        kind: PillKind.bad,
        trailing: TextButton(
          style: smallButtonStyle(),
          onPressed: () => ref.invalidate(teamDetailProvider(widget.id)),
          child: const Text('Try again'),
        ),
      );
    }
    if (detail == null) {
      return const SizedBox(
        height: 80,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final workspace = detail.workspace;
    final owner = workspace.myRole == 'owner';
    final manages = owner || workspace.myRole == 'admin';
    final busy = ref.watch(teamControllerProvider).busy;

    final members = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading('Members', count: workspace.members.length, first: true),
        for (final member in workspace.members)
          _MemberRow(
            workspace: workspace,
            member: member,
            enabled: !busy,
            onChanged: _reload,
          ),
        if (manages)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  style: smallButtonStyle(),
                  onPressed: busy ? null : () => _changeKey(workspace),
                  icon: const Icon(Icons.vpn_key_outlined),
                  label: const Text('Change the key'),
                ),
                if (owner)
                  FilledButton.icon(
                    style: dangerButtonStyle().merge(smallButtonStyle()),
                    onPressed: busy ? null : () => _deleteWorkspace(workspace),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete workspace'),
                  ),
              ],
            ),
          ),
      ],
    );
    final activity = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading('Activity', first: true),
        if (detail.activity.isEmpty) const NoteText('Nothing yet.'),
        for (final (index, event) in detail.activity.take(50).indexed) ...[
          if (index > 0) Divider(height: 1, color: AppColors.border),
          _ActivityRow(event),
        ],
        if (detail.activity.length > 50)
          const NoteText('Only the 50 newest entries are shown.'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.active)
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: () => _team.setActiveWorkspace(null),
                child: const Text('Go back to Personal'),
              )
            else
              FilledButton(
                style: smallButtonStyle(),
                onPressed: () => _team.setActiveWorkspace(widget.id),
                child: const Text('Use this workspace'),
              ),
            if (manages)
              OutlinedButton.icon(
                style: smallButtonStyle(),
                onPressed: busy ? null : _invite,
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Invite'),
              ),
            OutlinedButton.icon(
              style: smallButtonStyle(),
              onPressed: _syncing ? null : _sync,
              icon: const Icon(Icons.sync),
              label: Text(_syncing ? 'Syncing' : 'Sync now'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 632
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [members, const SizedBox(height: 18), activity],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: members),
                    const SizedBox(width: 32),
                    Expanded(child: activity),
                  ],
                ),
        ),
      ],
    );
  }
}

class _MemberRow extends ConsumerWidget {
  const _MemberRow({
    required this.workspace,
    required this.member,
    required this.enabled,
    required this.onChanged,
  });

  final WorkspaceDetail workspace;
  final WorkspaceMember member;
  final bool enabled;
  final Future<void> Function() onChanged;

  Future<void> _menu(BuildContext context, WidgetRef ref, Offset at) async {
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: [
        if (member.role != 'admin')
          const AppMenuItem(
            value: 'admin',
            icon: Icons.admin_panel_settings_outlined,
            label: 'Make admin',
          ),
        if (member.role != 'member')
          const AppMenuItem(
            value: 'member',
            icon: Icons.person_outline,
            label: 'Make member',
          ),
        const PopupMenuDivider(),
        const AppMenuItem(
          value: 'remove',
          icon: Icons.person_remove_outlined,
          label: 'Remove',
          danger: true,
        ),
      ],
    );
    if (action == null || !context.mounted) return;
    final team = ref.read(teamControllerProvider.notifier);
    if (action == 'remove') {
      final confirmed = await confirmDanger(
        context,
        title: 'Remove member?',
        message:
            '${member.email} will no longer see "${workspace.name}". Change '
            'the key afterwards, so that their old key opens nothing.',
        action: 'Remove',
      );
      if (!confirmed) return;
      await team.removeMember(workspace.id, member.userId);
    } else {
      await team.setMemberRole(workspace.id, member.userId, action);
    }
    await onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final joined = member.joinedAt;
    final canManage =
        member.role != 'owner' &&
        (workspace.myRole == 'owner' || workspace.myRole == 'admin');
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Row(
        children: [
          Avatar(member.email),
          const SizedBox(width: 11),
          Expanded(
            child: CardText(
              member.email,
              'Joined ${joined == null ? 'recently' : formatDay(joined)}',
              titleSize: 13.5,
            ),
          ),
          const SizedBox(width: 8),
          _RolePill(member.role),
          if (canManage && enabled)
            MoreButton(onOpen: (at) => _menu(context, ref, at))
          else
            const SizedBox(width: 32),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow(this.event);

  final AuditEvent event;

  @override
  Widget build(BuildContext context) {
    final at = event.createdAt;
    return Tooltip(
      message: [
        if (at != null) formatSecond(at),
        if (event.ip.isNotEmpty) event.ip,
      ].join('\n'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: event.actorEmail ?? event.actorId,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: [
                        '',
                        event.action,
                        if (event.target.isNotEmpty) event.target,
                        if (event.revision > 0) '(version ${event.revision})',
                      ].join(' '),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
            const SizedBox(width: 14),
            Text(
              at == null ? '' : timeAgo(at),
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteDialog extends ConsumerStatefulWidget {
  const _InviteDialog({required this.workspaceId});

  final String workspaceId;

  @override
  ConsumerState<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends ConsumerState<_InviteDialog> {
  final _email = TextEditingController();
  String _role = 'member';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final email = _email.text.trim();
    if (_busy) return;
    if (email.isEmpty) {
      setState(() => _error = 'Enter an email address');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final team = ref.read(teamControllerProvider.notifier);
    final person = await team.invite(widget.workspaceId, email);
    final added =
        person != null &&
        await team.addMember(
          workspaceId: widget.workspaceId,
          userId: person.userId,
          publicKey: person.publicKey,
          role: _role,
        );
    if (!mounted) return;
    if (added) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error =
          ref.read(teamControllerProvider).error ?? 'Could not add this person';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite to the workspace'),
      content: SizedBox(
        width: 380,
        child: OnCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                label: 'Email',
                hint: 'teammate@example.com',
                helper: 'They need a Connexia account on the same server',
                controller: _email,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                errorText: _error,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _invite(),
              ),
              const SizedBox(height: 14),
              ChoiceRow(
                options: const [
                  ('member', 'Member', Icons.person_outline),
                  ('admin', 'Admin', Icons.admin_panel_settings_outlined),
                ],
                value: _role,
                onChanged: (value) => setState(() => _role = value),
              ),
              const SizedBox(height: 8),
              NoteText(
                _role == 'admin'
                    ? 'Can also invite and remove people.'
                    : 'Can use and change everything in the workspace.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _invite,
          child: Text(_busy ? 'Adding' : 'Invite'),
        ),
      ],
    );
  }
}
