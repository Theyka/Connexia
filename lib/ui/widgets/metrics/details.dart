import 'package:flutter/material.dart';

import '../../../core/ssh/metrics_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/metrics_text.dart';
import '../kit.dart';
import 'metric_parts.dart';

const _waiting = 'Waiting for data…';

/// The hardware and software of a server.
class ServerFacts extends StatelessWidget {
  const ServerFacts({super.key, required this.sample});

  final MetricSample? sample;

  @override
  Widget build(BuildContext context) {
    final s = sample;
    final system = s?.sysInfo;
    if (s == null || system == null) {
      return MetricBox(
        child: Text('Waiting for the first reading…', style: smallText),
      );
    }
    final cores = coresOf(s);
    final storage = s.disks.fold(0.0, (sum, disk) => sum + disk.totalMb);
    final uptime = s.uptimeSec;
    final facts = [
      (Icons.computer_outlined, 'Operating system', system.prettyName),
      (Icons.memory_outlined, 'Processor', cleanCpuModel(system.cpuModel)),
      (
        Icons.grid_view,
        'Processor cores',
        cores == null ? '' : plural(cores, 'core'),
      ),
      (
        Icons.developer_board_outlined,
        'Memory (RAM)',
        s.memTotalMb == null ? '' : memF(s.memTotalMb!),
      ),
      (
        Icons.save_outlined,
        'Total storage',
        s.disks.isEmpty
            ? ''
            : '${memF(storage)}'
                  '${s.disks.length > 1 ? ' on ${s.disks.length} disks' : ''}',
      ),
      (
        Icons.schedule,
        'Running for',
        uptime == null
            ? ''
            : '${formatUptime(uptime)} (since ${sinceDate(uptime)})',
      ),
      (Icons.badge_outlined, 'Server name', system.hostname),
      (Icons.architecture, 'Architecture', archName(system.arch)),
      (Icons.settings_suggest_outlined, 'Linux kernel', system.kernel),
    ];
    return MetricBox(
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 18.0;
          final columns = ((constraints.maxWidth + gap) ~/ (240 + gap)).clamp(
            1,
            facts.length,
          );
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (icon, label, value) in facts)
                SizedBox(
                  width: width.floorToDouble(),
                  child: _fact(icon, label, value),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _fact(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.cardHover,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 16, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: smallText),
              SelectableText(
                value.isEmpty ? 'Unknown' : value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: mediumWeight,
                  color: value.isEmpty
                      ? AppColors.textFaint
                      : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The programs other computers can reach.
class OpenPorts extends StatefulWidget {
  const OpenPorts({super.key, required this.sample});

  final MetricSample? sample;

  @override
  State<OpenPorts> createState() => _OpenPortsState();
}

class _OpenPortsState extends State<OpenPorts> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sample = widget.sample;
    final ports = [...?sample?.ports]..sort((a, b) => a.port.compareTo(b.port));
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final port in ports)
        if ('${port.port} ${portService(port)} ${port.process} ${port.proto}'
            .toLowerCase()
            .contains(query))
          port,
    ];
    final reachable = ports.where(portIsPublic).length;
    return MetricCard(
      icon: Icons.cable,
      title: 'Open ports',
      help:
          'Ports are doors that let other computers reach a program on this '
          'server. "Reachable" ports accept outside connections; "This server '
          'only" ports can only be used locally.',
      trailing: ports.isEmpty
          ? null
          : Text(
              '${ports.length} open, $reachable reachable',
              style: smallText,
            ),
      children: [
        if (sample == null)
          Text(_waiting, style: smallText)
        else if (ports.isEmpty)
          Text(
            'No open ports reported (listing them may need admin rights).',
            style: cellText,
          )
        else ...[
          if (ports.length > 10) ...[
            SearchBox(
              controller: _search,
              hint: 'Search by port, service or program',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
          ],
          if (shown.isEmpty) const NoResults(),
          for (final port in shown) _row(port),
        ],
      ],
    );
  }

  Widget _row(PortRow port) {
    final service = portService(port);
    final details = [
      port.proto.toUpperCase(),
      if (port.process.isNotEmpty && port.process != service) port.process,
    ].join(', ');
    return Container(
      constraints: const BoxConstraints(minHeight: 38),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Text(
              '${port.port}',
              style: codeText.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: service,
                style: cellText.copyWith(color: AppColors.textPrimary),
                children: [TextSpan(text: '  $details', style: smallText)],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          portIsPublic(port)
              ? const Pill('Reachable', kind: PillKind.info)
              : const Pill('This server only'),
        ],
      ),
    );
  }
}

/// Who is signed in now, and who was before.
class SignIns extends StatelessWidget {
  const SignIns({super.key, required this.sample});

  final MetricSample? sample;

  @override
  Widget build(BuildContext context) {
    final logins = sample?.logins;
    if (logins == null) {
      return MetricBox(child: Text(_waiting, style: smallText));
    }
    final now = logins.where((login) => login.active).toList();
    final before = logins.where((login) => !login.active).take(10).toList();
    return MetricBox(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth > 610;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._group(
                'Signed in now',
                now,
                'Nobody is signed in right now.',
                wide,
              ),
              const SizedBox(height: 18),
              ..._group(
                'Recent sign-ins',
                before,
                'No recent sign-ins recorded.',
                wide,
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _group(
    String title,
    List<LoginRow> logins,
    String empty,
    bool wide,
  ) => [
    Text.rich(
      TextSpan(
        text: title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        children: [
          TextSpan(
            text: '  ${logins.length}',
            style: smallText.copyWith(fontWeight: FontWeight.w400),
          ),
        ],
      ),
    ),
    const SizedBox(height: 6),
    if (logins.isEmpty) Text(empty, style: cellText),
    if (logins.isNotEmpty && wide)
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: _columns(
          const SizedBox.shrink(),
          Text('User', style: smallText),
          Text('Connected from', style: smallText),
          Text('Signed in at', style: smallText),
          Text('Session', style: smallText),
        ),
      ),
    for (final login in logins) wide ? _wideRow(login) : _narrowRow(login),
  ];

  Widget _columns(
    Widget icon,
    Widget user,
    Widget from,
    Widget at,
    Widget end,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Align(alignment: Alignment.centerLeft, child: icon),
        ),
        SizedBox(width: 120, child: user),
        const SizedBox(width: 10),
        Expanded(child: from),
        const SizedBox(width: 10),
        Expanded(child: at),
        const SizedBox(width: 10),
        SizedBox(
          width: 130,
          child: Align(alignment: Alignment.centerRight, child: end),
        ),
      ],
    );
  }

  Widget _icon(LoginRow login) => Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: login.active ? AppColors.successBg : AppColors.cardHover,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(
      Icons.person_outline,
      size: 16,
      color: login.active ? AppColors.success : AppColors.textSecondary,
    ),
  );

  Widget _text(String text, TextStyle style) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

  TextStyle get _userStyle => TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  Widget _wideRow(LoginRow login) {
    final info = describeLogin(login);
    return Container(
      height: 46,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: _columns(
        _icon(login),
        _text(login.user, _userStyle),
        _text(info.from, cellText),
        _text(info.at, cellText),
        login.active
            ? const Pill('Active now', kind: PillKind.ok)
            : _text(info.status, cellText),
      ),
    );
  }

  Widget _narrowRow(LoginRow login) {
    final info = describeLogin(login);
    final second = [
      if (info.at.isNotEmpty) info.at,
      if (!login.active && info.status.isNotEmpty) info.status,
    ].join(', ');
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Row(
        children: [
          _icon(login),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: login.user,
                    style: _userStyle,
                    children: [
                      TextSpan(
                        text: '  ${info.from}',
                        style: cellText.copyWith(fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (second.isNotEmpty) _text(second, smallText),
              ],
            ),
          ),
          if (login.active) ...[
            const SizedBox(width: 8),
            const Pill('Active now', kind: PillKind.ok),
          ],
        ],
      ),
    );
  }
}
