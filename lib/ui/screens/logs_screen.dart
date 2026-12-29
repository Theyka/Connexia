import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/sync/team_providers.dart';
import '../state/connection_helpers.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/formats.dart';
import '../utils/host_icons.dart';
import '../widgets/kit.dart';
import '../widgets/tunnel_details_panel.dart';

enum _Show {
  all('All sessions'),
  active('Active'),
  ended('Ended'),
  tunnels('Tunnels'),
  tunnelErrors('Tunnel errors');

  const _Show(this.label);

  final String label;

  bool get isTunnels => this == tunnels || this == tunnelErrors;
}

class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  _Show _show = _Show.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_show.isTunnels && _scroll.position.extentAfter < 300) {
      ref.read(sessionLogsProvider.notifier).loadMore();
    }
  }

  void _load() {
    if (_show.isTunnels) return;
    ref
        .read(sessionLogsProvider.notifier)
        .setFilter(
          query: _query,
          active: switch (_show) {
            _Show.active => true,
            _Show.ended => false,
            _ => null,
          },
        );
  }

  Future<void> _clear() async {
    final tunnels = _show.isTunnels;
    final confirmed = await confirmDanger(
      context,
      title: tunnels ? 'Clear tunnel logs?' : 'Clear logs?',
      message: tunnels
          ? 'Remove everything that was written down about your tunnels? This '
                'cannot be undone.'
          : 'Remove all logged sessions? This cannot be undone.',
      action: 'Clear',
    );
    if (!confirmed) return;
    if (tunnels) {
      await ref.read(appDatabaseProvider).clearTunnelLogs();
    } else {
      await ref.read(sessionLogsProvider.notifier).clearAll();
    }
    if (!mounted) return;
    _search.clear();
    setState(() {
      _query = '';
      _show = tunnels ? _Show.tunnels : _Show.all;
    });
    _load();
    showMessage(context, 'Logs cleared');
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(sessionLogsProvider).valueOrNull;
    final tunnelLogs = ref.watch(tunnelLogsProvider).valueOrNull;
    final tunnels = _show.isTunnels;
    final count = tunnels ? tunnelLogs?.length ?? 0 : sessions?.total ?? 0;

    return AppPage(
      controller: _scroll,
      title: 'Logs',
      sub: count == 0
          ? tunnels
                ? 'What your tunnels did and why one failed'
                : 'When you connected and for how long'
          : '${plural(count, tunnels ? 'tunnel event' : 'session')}, newest first',
      actions: [
        OutlinedButton(
          onPressed: count == 0 ? null : _clear,
          child: const Text('Clear logs'),
        ),
      ],
      search: SearchBox(
        controller: _search,
        hint: 'Search logs',
        onChanged: (value) {
          setState(() => _query = value);
          _load();
        },
      ),
      filters: FilterChips(
        options: [for (final show in _Show.values) (show, show.label)],
        value: _show,
        onChanged: (show) {
          setState(() => _show = show);
          _load();
        },
      ),
      slivers: tunnels ? _tunnelRows(tunnelLogs) : _sessionRows(sessions),
    );
  }

  Widget _fill(Widget child) =>
      SliverFillRemaining(hasScrollBody: false, child: child);

  Widget _rows(int count, Widget Function(int index) row) => SliverPadding(
    padding: AppPage.padding(context),
    sliver: SliverListBox(
      itemCount: count,
      itemBuilder: (context, index) => row(index),
    ),
  );

  List<Widget> _sessionRows(SessionLogsState? state) {
    if (state == null) {
      return [_fill(const Center(child: CircularProgressIndicator()))];
    }
    if (state.logs.isEmpty) {
      return [
        _fill(
          _query.trim().isNotEmpty
              ? const NoResults()
              : _show != _Show.all
              ? const NoResults('Nothing here')
              : const EmptyPage(
                  icon: Icons.receipt_long_outlined,
                  title: 'No sessions yet',
                  message:
                      'Every connection is written down here with its start, '
                      'end and duration.',
                ),
        ),
      ];
    }
    final hosts = ref.watch(scopedHostsProvider).valueOrNull ?? const [];
    return [
      _rows(state.logs.length, (index) {
        final log = state.logs[index];
        return _SessionRow(
          log: log,
          host: hosts
              .where(
                (host) =>
                    host.address == log.address &&
                    (host.username.isEmpty || host.username == log.username),
              )
              .firstOrNull,
        );
      }),
      if (state.hasMore)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Center(
              child: OutlinedButton(
                onPressed: state.loadingMore
                    ? null
                    : ref.read(sessionLogsProvider.notifier).loadMore,
                child: Text(state.loadingMore ? 'Loading' : 'Show more'),
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> _tunnelRows(List<TunnelLog>? logs) {
    if (logs == null) {
      return [_fill(const Center(child: CircularProgressIndicator()))];
    }
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final log in logs)
        if (_show == _Show.tunnels || log.level == 'error')
          if ([
            log.tunnelName,
            tunnelTypeName(log.tunnelType),
            log.message,
          ].any((text) => text.toLowerCase().contains(q)))
            log,
    ];
    if (shown.isEmpty) {
      return [
        _fill(
          q.isNotEmpty
              ? const NoResults()
              : logs.isNotEmpty
              ? const NoResults('Nothing here')
              : const EmptyPage(
                  icon: Icons.lan_outlined,
                  title: 'Nothing about tunnels yet',
                  message:
                      'When a tunnel starts, stops or fails, it is written '
                      'down here with the full error.',
                ),
        ),
      ];
    }
    return [
      _rows(
        shown.length,
        (index) =>
            _TunnelLogRow(key: ValueKey(shown[index].id), log: shown[index]),
      ),
    ];
  }
}

class _SessionRow extends ConsumerWidget {
  const _SessionRow({required this.log, required this.host});

  final SessionLog log;

  /// The saved host this session was for, if there still is one.
  final Host? host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = this.host;
    final ended = log.disconnectedAt;
    final login = log.username.isEmpty
        ? log.address
        : '${log.username}@${log.address}';
    final started = formatMinute(log.connectedAt);
    final small = TextStyle(
      fontSize: 12.5,
      color: AppColors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 560;
        return ListRow(
          child: Row(
            children: [
              IconTile(
                host == null ? Icons.terminal : hostIcon(host),
                small: true,
                color: host == null
                    ? null
                    : hostColor(
                        host,
                        ref.watch(scopedGroupsProvider).valueOrNull ?? const [],
                      ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Tooltip(
                  message: ended == null
                      ? 'Connected ${formatSecond(log.connectedAt)}'
                      : 'Connected ${formatSecond(log.connectedAt)}\n'
                            'Ended ${formatSecond(ended)}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CardText(
                        host?.name ?? log.address,
                        login,
                        titleSize: 13.5,
                      ),
                      if (narrow) Text(started, style: small),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Pill(
                ended == null ? 'Active' : 'Ended',
                kind: ended == null ? PillKind.ok : PillKind.plain,
              ),
              if (!narrow) ...[
                SizedBox(
                  width: 150,
                  child: Text(
                    started,
                    textAlign: TextAlign.right,
                    style: small,
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    ended == null
                        ? ''
                        : formatDuration(ended.difference(log.connectedAt)),
                    textAlign: TextAlign.right,
                    style: small,
                  ),
                ),
              ],
              const SizedBox(width: 6),
              if (host == null)
                const SizedBox(width: 32)
              else
                ToolButton(
                  icon: protocolIcon(HostProtocol.fromId(host.protocol)),
                  tooltip: 'Connect to ${host.name}',
                  onTap: () => connectSavedHost(context, ref, host),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Shows the first line; a click opens the whole message.
class _TunnelLogRow extends StatefulWidget {
  const _TunnelLogRow({super.key, required this.log});

  final TunnelLog log;

  @override
  State<_TunnelLogRow> createState() => _TunnelLogRowState();
}

class _TunnelLogRowState extends State<_TunnelLogRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    final failed = log.level == 'error';
    final message = log.message.trim();
    final long = message.contains('\n') || message.length > 70;
    return ListRow(
      onTap: long ? () => setState(() => _open = !_open) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconTile(Icons.lan_outlined, small: true),
              const SizedBox(width: 13),
              Expanded(
                child: CardText(
                  log.tunnelName,
                  message.split('\n').first,
                  titleSize: 13.5,
                ),
              ),
              if (failed) ...[
                const SizedBox(width: 12),
                const Pill('Failed', kind: PillKind.bad),
              ],
              const SizedBox(width: 12),
              Tooltip(
                message: formatSecond(log.createdAt),
                child: Text(
                  timeAgo(log.createdAt),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 26,
                child: long
                    ? Icon(
                        _open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: AppColors.textSecondary,
                      )
                    : null,
              ),
            ],
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 4, 4),
              child: CodeBox(child: SelectableText(message)),
            ),
        ],
      ),
    );
  }
}
