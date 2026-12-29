import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/sync/sync_controller.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../state/ui_prefs.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../widgets/command_palette.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';
import '../widgets/session_tab.dart';
import '../widgets/sidebar.dart';
import '../widgets/window_title_bar.dart';
import 'active_connections_screen.dart';
import 'hosts_screen.dart';
import 'keys_screen.dart';
import 'known_hosts_screen.dart';
import 'logs_screen.dart';
import 'metrics_screen.dart';
import 'remote_screen.dart';
import 'settings_screen.dart';
import 'sftp_screen.dart';
import 'snippets_screen.dart';
import 'teams_screen.dart';
import 'terminal_screen.dart';
import 'tunnels_screen.dart';

bool _isSession(AppSection section) =>
    section == AppSection.terminals || section == AppSection.remotes;

/// The page to show. Sessions can be gone while their page is still chosen;
/// then this is the list of hosts.
AppSection _shownSection(WidgetRef ref, {required bool phone}) {
  final section = ref.watch(appSectionProvider);
  if (!_isSession(section)) return section;
  if (phone && !ref.watch(liveSessionViewProvider)) return section;
  final open = section == AppSection.terminals
      ? ref.watch(sessionManagerProvider.select((m) => m.sessions.isNotEmpty))
      : ref.watch(remoteManagerProvider.select((m) => m.sessions.isNotEmpty));
  return open ? section : AppSection.hosts;
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// In a small window the full sidebar opens over the page.
  bool _sidebarOver = false;

  void _go(AppSection section) {
    ref.read(liveSessionViewProvider.notifier).state = false;
    ref.read(appSectionProvider.notifier).state = section;
    if (_sidebarOver) setState(() => _sidebarOver = false);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < phoneWidth;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final section = _shownSection(ref, phone: phone);

    final pages = Navigator(
      key: appNavigatorKey,
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => const _AppShell(),
      ),
    );

    return Scaffold(
      backgroundColor: phone ? AppColors.background : AppColors.canvas,
      bottomNavigationBar: phone && !typing
          ? _BottomBar(current: section, onSelect: _go)
          : null,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: phone
                ? Column(
                    children: [
                      if (isDesktop)
                        const WindowTitleBar()
                      else if (_isSession(section) &&
                          ref.watch(liveSessionViewProvider))
                        const _PhoneTabs(),
                      Expanded(child: pages),
                    ],
                  )
                : _wide(section, pages, narrow: width < 1020),
          ),
          // NSWindow resizes from its edges natively, and window_manager does not
          // implement startResizing() on macOS.
          if (Platform.isWindows || Platform.isLinux)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1,
              child: WindowResizeHandles(),
            ),
        ],
      ),
    );
  }

  Widget _wide(AppSection section, Widget pages, {required bool narrow}) {
    final prefs = ref.watch(uiPrefsProvider);
    final compact = narrow ? !_sidebarOver : prefs.compact;
    return Stack(
      children: [
        Row(
          children: [
            AnimatedContainer(
              duration: Sidebar.slide,
              curve: Sidebar.curve,
              width: narrow || compact
                  ? Sidebar.compactWidth
                  : Sidebar.fullWidth,
            ),
            Expanded(
              child: Column(
                children: [
                  const WindowTitleBar(),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(0, 0, 10, 10),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: pages,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (narrow && _sidebarOver)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _sidebarOver = false),
            ),
          ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: narrow && _sidebarOver ? AppColors.popShadow : null,
            ),
            child: Sidebar(
              current: section,
              compact: compact,
              onSelect: _go,
              onToggle: () {
                if (narrow) {
                  setState(() => _sidebarOver = !_sidebarOver);
                } else {
                  prefs.setCompact(!compact);
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The pages people use most, at the bottom of a phone.
class _BottomBar extends ConsumerWidget {
  const _BottomBar({required this.current, required this.onSelect});

  final AppSection current;
  final ValueChanged<AppSection> onSelect;

  static const _pages = [
    (AppSection.hosts, 'Hosts', Icons.dns_outlined),
    (AppSection.terminals, 'Sessions', Icons.terminal),
    (AppSection.sftp, 'Files', Icons.folder_outlined),
    (AppSection.metrics, 'Metrics', Icons.query_stats_outlined),
  ];

  static final _rest = [
    for (final section in [...sidebarSections, AppSection.settings])
      if (!_pages.any((page) => page.$1 == section)) section,
  ];

  Future<void> _openMore(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) async {
    final sync = ref.read(syncControllerProvider);
    final (syncLabel, syncIcon, _) = syncStatusText(sync);
    final action = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        AppMenuItem(
          value: () => showCommandPalette(ref),
          icon: Icons.search,
          label: 'Search or connect',
        ),
        const PopupMenuDivider(),
        for (final section in _rest)
          AppMenuItem(
            value: () => onSelect(section),
            icon: section.icon,
            label: section.label,
          ),
        const PopupMenuDivider(),
        AppMenuItem(
          value: sync.status == SyncStatus.signedIn
              ? () => ref.read(syncControllerProvider.notifier).syncNow()
              : () => onSelect(AppSection.settings),
          icon: syncIcon,
          label: syncLabel,
        ),
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = current == AppSection.remotes
        ? AppSection.terminals
        : current;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              for (final (section, label, icon) in _pages)
                _button(
                  icon,
                  label,
                  selected: shown == section,
                  onTap: (_) => onSelect(section),
                ),
              _button(
                Icons.menu,
                'More',
                selected: _rest.contains(shown),
                onTap: (position) => _openMore(context, ref, position),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(
    IconData icon,
    String label, {
    required bool selected,
    required void Function(Offset position) onTap,
  }) {
    final color = selected ? AppColors.accent : AppColors.textSecondary;
    return Expanded(
      child: Builder(
        builder: (context) => Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            onTap: () {
              final box = context.findRenderObject()! as RenderBox;
              onTap(box.localToGlobal(Offset(box.size.width, 0)));
            },
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 21, color: color),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: mediumWeight,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The open sessions, above the one that is shown on a phone.
class _PhoneTabs extends ConsumerStatefulWidget {
  const _PhoneTabs();

  @override
  ConsumerState<_PhoneTabs> createState() => _PhoneTabsState();
}

class _PhoneTabsState extends ConsumerState<_PhoneTabs> {
  /// Terminals (`t:<id>`) and remote desktops (`r:<id>`) in the order they
  /// were opened.
  final List<String> _order = [];

  void _show(AppSection section) {
    ref.read(appSectionProvider.notifier).state = section;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(sessionManagerProvider);
    final remoteManager = ref.watch(remoteManagerProvider);
    final section = ref.watch(appSectionProvider);
    final terminals = {
      for (final session in manager.sessions) 't:${session.id}': session,
    };
    final remotes = {
      for (final session in remoteManager.sessions) 'r:${session.id}': session,
    };
    final keys = [...terminals.keys, ...remotes.keys];
    // A reconnected session gets a new id but keeps its place.
    for (final session in manager.sessions) {
      final index = _order.indexOf('t:${session.replacesId}');
      if (index >= 0 && !_order.contains('t:${session.id}')) {
        _order[index] = 't:${session.id}';
      }
    }
    _order.removeWhere((key) => !keys.contains(key));
    _order.addAll(keys.where((key) => !_order.contains(key)));

    Widget tab(String key) {
      final terminal = terminals[key];
      if (terminal != null) {
        return SessionTab(
          session: terminal,
          selected:
              section == AppSection.terminals &&
              terminal.id == manager.activeSessionId,
          onTap: () {
            manager.activeSessionId = terminal.id;
            _show(AppSection.terminals);
          },
          onClose: () => manager.closeSession(terminal),
          onReconnect: () => manager.reconnect(terminal),
          onDuplicate: () => manager.duplicateSession(terminal),
          onRename: (label) => manager.renameSession(terminal, label),
        );
      }
      final remote = remotes[key]!;
      return RemoteTab(
        session: remote,
        selected:
            section == AppSection.remotes &&
            remote.id == remoteManager.activeId,
        onTap: () {
          remoteManager.setActive(remote.id);
          _show(AppSection.remotes);
        },
        onClose: () => remoteManager.close(remote.id),
        onReconnect: () => remoteManager.reconnect(remote.id),
        onDuplicate: () => remoteManager.duplicate(remote.id),
        onRename: (title) => remoteManager.rename(remote.id, title),
      );
    }

    final snippets = ref.watch(terminalSnippetsOpenProvider);
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 46 - TabView.height),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: _order.length,
                separatorBuilder: (_, _) => const SizedBox(width: 2),
                itemBuilder: (context, index) => tab(_order[index]),
              ),
            ),
          ),
          ToolButton(
            icon: Icons.code,
            iconSize: 18,
            size: 36,
            selected: snippets,
            tooltip: snippets ? 'Hide snippets' : 'Show snippets',
            onTap: () => ref.read(terminalSnippetsOpenProvider.notifier).state =
                !snippets,
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _AppShell extends ConsumerWidget {
  const _AppShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps syncing while no page shows its state.
    ref.watch(syncControllerProvider);

    final phone = isPhone(context);
    final section = _shownSection(ref, phone: phone);
    final hasSessions = ref.watch(
      sessionManagerProvider.select((m) => m.sessions.isNotEmpty),
    );
    final live = !phone || ref.watch(liveSessionViewProvider);
    final selection = ref.watch(selectionBarProvider);

    ref.listen(appSectionProvider, (_, _) {
      ref.read(selectionBarProvider.notifier).state = null;
      ref.read(hoveredEditTargetProvider.notifier).state = null;
    });

    return Material(
      color: AppColors.background,
      child: Stack(
        children: [
          Positioned.fill(
            child: IndexedStack(
              index: section.index,
              children: [
                const HostsScreen(),
                const MetricsScreen(),
                const KeysScreen(),
                const TunnelsScreen(),
                const SnippetsScreen(),
                const KnownHostsScreen(),
                const LogsScreen(),
                const TeamsScreen(),
                const SettingsScreen(),
                if (!live)
                  const ActiveConnectionsScreen()
                else if (hasSessions)
                  const TerminalScreen()
                else
                  const SizedBox.shrink(),
                live ? const RemoteScreen() : const ActiveConnectionsScreen(),
                const SftpScreen(),
              ],
            ),
          ),
          if (selection != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 20,
              child: Center(
                child: MultiSelectBar(
                  count: selection.count,
                  actions: selection.actions,
                  onClose: selection.onClose,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
