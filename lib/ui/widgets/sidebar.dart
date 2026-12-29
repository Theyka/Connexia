import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ssh/tunnel_manager.dart';
import '../../core/sync/sync_controller.dart';
import '../../core/sync/team_controller.dart';
import '../../core/sync/team_providers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import 'kit.dart';
import 'line_icon.dart';
import 'logo.dart';
import 'window_title_bar.dart';

/// The pages of the app. The icons stand on the same spot in the full and the
/// compact sidebar, so opening and closing only slides the edge and fades the
/// words.
class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.current,
    required this.compact,
    required this.onSelect,
    required this.onToggle,
  });

  static const double fullWidth = 232;
  static const double compactWidth = 66;
  static const slide = Duration(milliseconds: 240);
  static const curve = Cubic(0.4, 0, 0.2, 1);

  final AppSection current;
  final bool compact;
  final ValueChanged<AppSection> onSelect;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: slide,
      curve: curve,
      width: compact ? compactWidth : fullWidth,
      color: AppColors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The buttons of a Mac window are drawn over this corner.
          WindowDragRegion(child: SizedBox(height: Platform.isMacOS ? 34 : 12)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _brand(),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final section in sidebarSections)
                    _SectionButton(
                      section: section,
                      compact: compact,
                      selected: current == section,
                      onTap: () => onSelect(section),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              children: [
                _SyncButton(compact: compact, onSelect: onSelect),
                _SectionButton(
                  section: AppSection.settings,
                  compact: compact,
                  selected: current == AppSection.settings,
                  onTap: () => onSelect(AppSection.settings),
                ),
                const SizedBox(height: 8),
                _AccountButton(compact: compact, onSelect: onSelect),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _brand() {
    return AnimatedContainer(
      duration: slide,
      curve: curve,
      height: compact ? 72 : 32,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(
              child: WindowDragRegion(child: SizedBox.expand()),
            ),
            const Positioned(
              left: 5,
              top: 0,
              child: IgnorePointer(child: ConnexiaMark(size: 32)),
            ),
            Positioned(
              left: 47,
              top: 0,
              height: 32,
              child: IgnorePointer(
                child: SidebarFade(
                  hidden: compact,
                  child: Center(
                    child: Text(
                      'Connexia',
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.32,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedPositioned(
              duration: slide,
              curve: curve,
              top: compact ? 40 : 0,
              left: compact ? 5 : fullWidth - 24 - 32,
              child: LineButton(
                shape: LineShape.sidebar,
                tooltip: compact ? 'Show full sidebar' : 'Compact sidebar',
                onTap: onToggle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Words fade out quickly when the sidebar closes and come back once there is
/// room for them.
class SidebarFade extends StatelessWidget {
  const SidebarFade({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: hidden ? 0 : 1,
      duration: Duration(milliseconds: hidden ? 80 : 240),
      curve: hidden ? Curves.easeIn : const Interval(0.42, 1),
      child: child,
    );
  }
}

class _NavButton extends StatefulWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.compact,
    this.selected = false,
    this.iconColor,
    this.tooltip,
    this.count = 0,
    required this.onTap,
  });

  final Widget Function(Color color) icon;
  final String label;
  final bool compact;
  final bool selected;
  final Color? iconColor;
  final String? tooltip;
  final int count;
  final VoidCallback? onTap;

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.selected || _hovered
        ? AppColors.textPrimary
        : AppColors.textSecondary;
    final button = Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            color: widget.selected
                ? AppColors.nav
                : _hovered
                ? AppColors.glass
                : null,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: widget.selected ? AppColors.navLine : Colors.transparent,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 11,
                top: 0,
                bottom: 0,
                width: 18,
                child: Center(
                  child: widget.icon(
                    widget.iconColor ??
                        (widget.selected ? AppColors.accent : color),
                  ),
                ),
              ),
              Positioned(
                left: 40,
                top: 0,
                bottom: 0,
                width: Sidebar.fullWidth - 24 - 40 - 12,
                child: SidebarFade(
                  hidden: widget.compact,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: color,
                          ),
                        ),
                      ),
                      if (widget.count > 0)
                        Text(
                          '${widget.count}',
                          style: TextStyle(
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: widget.selected
                                ? AppColors.textPrimary
                                : AppColors.textFaint,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip ?? (widget.compact ? widget.label : null);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: tooltip == null
          ? button
          : Tooltip(message: tooltip, child: button),
    );
  }
}

LineShape _shape(AppSection section) => switch (section) {
  AppSection.hosts => LineShape.server,
  AppSection.sftp => LineShape.folder,
  AppSection.metrics => LineShape.chart,
  AppSection.tunnels => LineShape.tunnel,
  AppSection.snippets || AppSection.terminals => LineShape.code,
  AppSection.keys => LineShape.key,
  AppSection.knownHosts => LineShape.shield,
  AppSection.logs => LineShape.list,
  AppSection.teams => LineShape.users,
  AppSection.settings => LineShape.settings,
  AppSection.remotes => LineShape.monitor,
};

class _SectionButton extends ConsumerWidget {
  const _SectionButton({
    required this.section,
    required this.compact,
    required this.selected,
    required this.onTap,
  });

  final AppSection section;
  final bool compact;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _NavButton(
      icon: (color) => LineIcon(_shape(section), size: 18, color: color),
      label: section.label,
      compact: compact,
      selected: selected,
      count: switch (section) {
        AppSection.hosts =>
          ref.watch(scopedHostsProvider).valueOrNull?.length ?? 0,
        AppSection.sftp => ref.watch(activeTransfersProvider),
        AppSection.tunnels => ref.watch(
          tunnelManagerProvider.select(
            (manager) => manager.all
                .where((tunnel) => tunnel.status == TunnelStatus.running)
                .length,
          ),
        ),
        _ => 0,
      },
      onTap: onTap,
    );
  }
}

/// Who is using the app and which workspace is open.
class _AccountButton extends ConsumerStatefulWidget {
  const _AccountButton({required this.compact, required this.onSelect});

  final bool compact;
  final ValueChanged<AppSection> onSelect;

  @override
  ConsumerState<_AccountButton> createState() => _AccountButtonState();
}

class _AccountButtonState extends ConsumerState<_AccountButton> {
  bool _hovered = false;

  /// The workspaces to pick from. There are none without an account, so then
  /// this goes to where people sign in.
  Future<void> _openMenu() async {
    if (ref.read(syncControllerProvider).status != SyncStatus.signedIn) {
      return widget.onSelect(AppSection.settings);
    }
    final box = context.findRenderObject()! as RenderBox;
    final active = ref.read(activeWorkspaceIdProvider);

    AppMenuItem<String> workspace(String? id, String name, IconData icon) =>
        AppMenuItem(
          value: id ?? '',
          icon: icon,
          label: name,
          trailing: id == active
              ? Icon(Icons.check, size: 16, color: AppColors.accent)
              : null,
        );

    final items = [
      workspace(null, 'Personal', Icons.person_outline),
      for (final summary in ref.read(teamControllerProvider).workspaces)
        workspace(summary.id, summary.name, Icons.groups_outlined),
    ];
    // Right above the button. The menu has 6 of padding at both ends.
    final height = items.fold(12.0, (sum, item) => sum + item.height);
    final id = await showContextMenuAt<String>(
      context: context,
      globalPosition: box.localToGlobal(Offset(0, -height - 6)),
      offset: Offset.zero,
      items: items,
      width: Sidebar.fullWidth - 24,
    );
    if (id == null || !mounted) return;
    await ref
        .read(teamControllerProvider.notifier)
        .setActiveWorkspace(id.isEmpty ? null : id);
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final signedIn = sync.status == SyncStatus.signedIn;
    final active = ref.watch(activeWorkspaceIdProvider);
    final workspace = ref
        .watch(teamControllerProvider)
        .workspaces
        .where((workspace) => workspace.id == active)
        .firstOrNull;
    final email = sync.email ?? '';
    final title =
        workspace?.name ?? (signedIn && email.isNotEmpty ? email : 'Personal');
    final sub = workspace != null
        ? plural(workspace.memberCount, 'member')
        : signedIn
        ? 'Personal'
        : 'Only on this device';

    final button = InkWell(
      onTap: _openMenu,
      onHover: (value) => setState(() => _hovered = value),
      hoverColor: Colors.transparent,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: _hovered ? AppColors.card : AppColors.glass,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 7,
              top: 9,
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFA9F0CF),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  title.characters.first.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight(650),
                    color: Color(0xFF12141A),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 45,
              top: 0,
              bottom: 0,
              width: Sidebar.fullWidth - 24 - 45 - 10,
              child: SidebarFade(
                hidden: widget.compact,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.3,
                              fontWeight: mediumWeight,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.3,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.unfold_more,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return widget.compact ? Tooltip(message: title, child: button) : button;
  }
}

/// What the sync is doing, in a few words, and whether that is a problem.
(String, IconData, Color?) syncStatusText(SyncState sync) {
  if (sync.status != SyncStatus.signedIn) {
    return ('Sync is off', Icons.cloud_off_outlined, null);
  }
  if (sync.busy) return ('Syncing…', Icons.cloud_sync_outlined, null);
  if (sync.error != null) {
    return ('Not synced', Icons.cloud_off_outlined, AppColors.danger);
  }
  if (sync.pendingSync) {
    return ('Changes waiting', Icons.cloud_upload_outlined, AppColors.warning);
  }
  final at = sync.lastSyncedAt;
  return (
    at == null ? 'Not synced yet' : 'Synced ${timeAgo(at).toLowerCase()}',
    Icons.cloud_done_outlined,
    null,
  );
}

class _SyncButton extends ConsumerStatefulWidget {
  const _SyncButton({required this.compact, required this.onSelect});

  final bool compact;
  final ValueChanged<AppSection> onSelect;

  @override
  ConsumerState<_SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends ConsumerState<_SyncButton> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final signedIn = sync.status == SyncStatus.signedIn;
    final (label, icon, color) = syncStatusText(sync);
    return _NavButton(
      icon: (fallback) => sync.busy
          ? SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            )
          : LineIcon(
              switch (icon) {
                Icons.cloud_off_outlined => LineShape.cloudOff,
                Icons.cloud_upload_outlined => LineShape.cloudUp,
                _ => LineShape.cloud,
              },
              size: 18,
              color: fallback,
            ),
      iconColor: color,
      label: label,
      compact: widget.compact,
      tooltip: [
        label,
        ?sync.error,
        if (!signedIn)
          'Sign in to have your hosts on every device'
        else if (!sync.busy)
          'Click to sync now',
      ].join('\n'),
      onTap: sync.busy
          ? null
          : signedIn
          ? () => ref.read(syncControllerProvider.notifier).syncNow()
          : () => widget.onSelect(AppSection.settings),
    );
  }
}
