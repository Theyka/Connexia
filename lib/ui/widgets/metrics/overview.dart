import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/ssh/metrics_service.dart';
import '../../state/providers.dart';
import '../../theme/app_colors.dart';
import '../../utils/metrics_text.dart';
import '../kit.dart';
import 'metric_parts.dart';

const _waiting = 'Waiting for data…';

class MetricsOverview extends StatelessWidget {
  const MetricsOverview({
    super.key,
    required this.hostId,
    required this.sample,
  });

  final String hostId;
  final MetricSample? sample;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardRows(
          minWidth: 210,
          children: [_processor(), _memory(), _storage(), _network()],
        ),
        _History(key: ValueKey(hostId), hostId: hostId),
        const MetricSectionTitle(
          'Workload and temperature',
          'How hard the server is working and how warm it runs',
        ),
        CardRows(minWidth: 380, children: [_workload(), _temperature()]),
        const MetricSectionTitle('Disks', 'Space used and free on each disk'),
        _disks(),
        const MetricSectionTitle(
          'Programs',
          'What uses the processor most right now',
        ),
        _programs(),
      ],
    );
  }

  Widget _processor() {
    final cpu = sample?.cpuPct;
    final cores = coresOf(sample);
    return _StatCard(
      icon: Icons.memory_outlined,
      title: 'Processor',
      help:
          'How much of the processor (CPU) is in use right now. Short spikes '
          'are normal; staying above 80% slows things down.',
      value: cpu == null ? '--' : cpu.toStringAsFixed(cpu < 10 ? 1 : 0),
      unit: '%',
      caption: cpu == null
          ? 'Measuring…'
          : cores == null
          ? 'Across all cores'
          : 'Across ${plural(cores, 'core')}',
      pct: cpu,
    );
  }

  Widget _memory() {
    final s = sample;
    final total = s?.memTotalMb ?? 0;
    final used = s?.memUsedMb;
    final pct = total > 0 ? s!.memPct : null;
    return _StatCard(
      icon: Icons.developer_board_outlined,
      title: 'Memory',
      help:
          'Working memory (RAM) used by running programs. When it fills up, '
          'the server slows down or starts closing programs.',
      value: pct?.toStringAsFixed(0) ?? '--',
      unit: '%',
      caption: used == null || total == 0
          ? _waiting
          : '${memF(used)} of ${memF(total)}',
      pct: pct,
    );
  }

  Widget _storage() {
    final disk = mainDisk(sample);
    return _StatCard(
      icon: Icons.save_outlined,
      title: 'Storage',
      help:
          'Space used on the main disk. Every disk is listed under Disks '
          'below.',
      value: disk?.pct.toStringAsFixed(0) ?? '--',
      unit: '%',
      caption: disk == null
          ? _waiting
          : '${memF(_free(disk))} free of ${memF(disk.totalMb)}',
      pct: disk?.pct,
    );
  }

  Widget _network() {
    final s = sample;
    final total = s == null
        ? const ['--', '']
        : bytesF(s.netRxRate + s.netTxRate).split(' ');
    return _StatCard(
      icon: Icons.swap_vert,
      title: 'Network',
      help:
          'Data the server is downloading and uploading per second, across '
          'all network cards.',
      value: total.first,
      unit: s == null ? '' : '${total.last}/s',
      caption: s == null
          ? _waiting
          : '${bytesF(s.netRxRate)}/s down, ${bytesF(s.netTxRate)}/s up',
    );
  }

  Widget _workload() {
    final s = sample;
    final ratio = loadRatio(s);
    final cores = coresOf(s);
    final word = ratio == null ? null : workloadWord(ratio);
    Widget trend(String label, double? load) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: smallText),
          Text(
            load == null ? '--' : '${(load / (cores ?? 1) * 100).round()}%',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
    return MetricCard(
      icon: Icons.speed,
      title: 'Workload',
      help:
          'How many tasks want the processor compared to how many it can run '
          'at once (Linux "load average"). Above 100% means tasks are queuing '
          'up and the server feels slow.',
      trailing: word == null ? null : Pill(word.$2, kind: levelPill(word.$1)),
      children: ratio == null
          ? [Text(_waiting, style: smallText)]
          : [
              BigValue('${(ratio * 100).round()}%', 'of capacity'),
              const SizedBox(height: 4),
              Text(
                ratio <= 1
                    ? 'The server could take on more work.'
                    : 'More work than '
                          '${cores == null ? 'it' : 'its $cores cores'} can '
                          'handle, so some tasks are waiting.',
                style: smallText,
              ),
              const SizedBox(height: 10),
              LevelBar(ratio * 100, level: word!.$1),
              const SizedBox(height: 14),
              Row(
                children: [
                  trend('Last minute', s!.load1),
                  trend('Last 5 minutes', s.load5),
                  trend('Last 15 minutes', s.load15),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Load average: '
                '${[s.load1, s.load5, s.load15].map((v) => v?.toStringAsFixed(2) ?? '--').join(', ')}'
                '${cores == null ? '' : ' on ${plural(cores, 'core')}'}',
                style: smallText,
              ),
            ],
    );
  }

  Widget _temperature() {
    final s = sample;
    final list = [...?s?.temps]..sort((a, b) => b.celsius.compareTo(a.celsius));
    final hottest = list.firstOrNull;
    final word = hottest == null ? null : tempWord(hottest.celsius);
    return MetricCard(
      icon: Icons.thermostat,
      title: 'Temperature',
      help:
          'Readings from the hardware sensors. Most servers are fine below '
          '75°C.',
      trailing: word == null ? null : Pill(word.$2, kind: levelPill(word.$1)),
      children: s == null
          ? [Text(_waiting, style: smallText)]
          : hottest == null
          ? [
              Text(
                "This server doesn't report any temperature sensors. That's "
                'normal for virtual and cloud servers.',
                style: cellText,
              ),
            ]
          : [
              BigValue(
                '${hottest.celsius.toStringAsFixed(0)}°C',
                sensorName(hottest),
              ),
              const SizedBox(height: 12),
              for (final temp in list.skip(1).take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sensorName(temp),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: cellText,
                        ),
                      ),
                      Text(
                        '${temp.celsius.toStringAsFixed(0)}°C',
                        style: cellText.copyWith(
                          color: levelText(tempWord(temp.celsius).$1),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
    );
  }

  Widget _disks() {
    final disks = [...?sample?.disks]
      ..sort((a, b) {
        if ((a.mount == '/') != (b.mount == '/')) {
          return a.mount == '/' ? -1 : 1;
        }
        return b.totalMb.compareTo(a.totalMb);
      });
    if (disks.isEmpty) {
      return MetricBox(
        child: Text(
          sample == null ? _waiting : 'No disks found',
          style: smallText,
        ),
      );
    }
    return MetricBox(
      child: Column(
        children: [
          for (final (index, disk) in disks.take(8).indexed) ...[
            if (index > 0) Divider(height: 29, color: AppColors.border),
            _disk(disk),
          ],
        ],
      ),
    );
  }

  Widget _disk(DiskInfo disk) {
    final name = diskName(disk);
    final level = pctLevel(disk.pct);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              disk.device.contains(':')
                  ? Icons.cloud_outlined
                  : Icons.save_outlined,
              size: 16,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                  children: [
                    TextSpan(
                      text:
                          '   ${disk.mount == name ? disk.device : '${disk.mount} on ${disk.device}'}',
                      style: smallText.copyWith(fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            if (level != Level.good) ...[
              Pill(
                level == Level.bad ? 'Almost full' : 'Filling up',
                kind: levelPill(level),
              ),
              const SizedBox(width: 8),
            ],
            Text('${disk.pct.toStringAsFixed(0)}% used', style: cellText),
          ],
        ),
        const SizedBox(height: 8),
        LevelBar(disk.pct),
        const SizedBox(height: 6),
        Text(
          '${memF(disk.usedMb)} used, ${memF(_free(disk))} free of '
          '${memF(disk.totalMb)}',
          style: smallText,
        ),
      ],
    );
  }

  Widget _programs() {
    final s = sample;
    final programs = s?.procs ?? const <ProcRow>[];
    final hasMemory = programs.any((program) => program.mem != null);
    final hasTime = programs.any((program) => program.elapsed.isNotEmpty);
    return MetricCard(
      icon: Icons.apps,
      title: 'Busiest programs',
      help: 'The programs using the most processor time right now.',
      trailing: s?.procCount == null
          ? null
          : Text('${s!.procCount} running in total', style: smallText),
      children: programs.isEmpty
          ? [Text(_waiting, style: smallText)]
          : [
              LayoutBuilder(
                builder: (context, constraints) {
                  final time = hasTime && constraints.maxWidth > 450;
                  return Column(
                    children: [
                      _programRow(
                        const ['Program', 'Processor', 'Memory', 'Running for'],
                        [smallText, smallText, smallText, smallText],
                        hasMemory,
                        time,
                      ),
                      const SizedBox(height: 7),
                      for (final program in programs.take(10))
                        Container(
                          height: 36,
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(color: AppColors.border),
                            ),
                          ),
                          child: _programRow(
                            [
                              program.name,
                              _pct(program.cpu),
                              _pct(program.mem),
                              friendlyElapsed(program.elapsed),
                            ],
                            [
                              cellText.copyWith(color: AppColors.textPrimary),
                              (program.cpu ?? 0) > 50
                                  ? cellText.copyWith(color: AppColors.warning)
                                  : cellText,
                              cellText,
                              smallText,
                            ],
                            hasMemory,
                            time,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
    );
  }

  static String _pct(double? value) =>
      value == null ? '--' : '${value.toStringAsFixed(1)}%';

  static double _free(DiskInfo disk) => math.max(0, disk.totalMb - disk.usedMb);

  Widget _programRow(
    List<String> texts,
    List<TextStyle> styles,
    bool hasMemory,
    bool hasTime,
  ) {
    Widget cell(int index, double width) => SizedBox(
      width: width,
      child: Text(
        texts[index],
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: styles[index],
      ),
    );
    return Row(
      children: [
        Expanded(
          child: Text(
            texts[0],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: styles[0],
          ),
        ),
        const SizedBox(width: 8),
        cell(1, 76),
        if (hasMemory) ...[const SizedBox(width: 8), cell(2, 76)],
        if (hasTime) ...[const SizedBox(width: 8), cell(3, 104)],
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.title,
    required this.help,
    required this.value,
    required this.unit,
    required this.caption,
    this.pct,
  });

  final IconData icon;
  final String title;
  final String help;
  final String value;
  final String unit;
  final String caption;
  final double? pct;

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final level = pct == null ? null : pctLevel(pct!);
    return MetricBox(
      padding: phone ? 13 : 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Icon(icon, size: 16, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: cellText,
                        ),
                      ),
                      if (!phone) ...[const SizedBox(width: 6), HelpMark(help)],
                    ],
                  ),
                ),
                if (level != null && !(phone && level == Level.good))
                  Pill(pctWord(level), kind: levelPill(level)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          BigValue(value, unit),
          const SizedBox(height: 4),
          Text(caption, style: smallText),
          if (pct != null) ...[
            const Spacer(),
            const SizedBox(height: 10),
            LevelBar(pct!),
          ],
        ],
      ),
    );
  }
}

class _History extends ConsumerStatefulWidget {
  const _History({super.key, required this.hostId});

  final String hostId;

  @override
  ConsumerState<_History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<_History> {
  int _hours = 24;
  List<HostMetric>? _rows;
  String? _error;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await ref
          .read(metricsControllerProvider)
          .history(widget.hostId, limit: 6000);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'History',
          trailing: SegmentBar<int>(
            options: const [
              (1, '1 h', null),
              (24, '24 h', null),
              (168, '7 d', null),
            ],
            value: _hours,
            onChanged: (hours) => setState(() => _hours = hours),
          ),
        ),
        _content(),
      ],
    );
  }

  Widget _content() {
    if (_error != null) return Notice(_error!, kind: PillKind.bad);
    if (_rows == null) return const BusyBlock();
    final since = DateTime.now().subtract(Duration(hours: _hours));
    final rows = [
      for (final row in _rows!)
        if (row.ts.isAfter(since)) row,
    ];
    if (rows.isEmpty) {
      return SizedBox(
        height: 110,
        child: Center(
          child: Text(
            'No readings in this time yet. They are collected while Connexia '
            'is open.',
            textAlign: TextAlign.center,
            style: smallText,
          ),
        ),
      );
    }
    Widget chart(
      String title,
      double? Function(HostMetric) value,
      String Function(double) format,
    ) => HistoryChart(
      title: title,
      format: format,
      readings: [
        for (final row in rows)
          if (value(row) case final number?) (row.ts, number),
      ],
    );
    String percent(double value) => '${value.toStringAsFixed(0)}%';
    String speed(double value) => '${bytesF(value)}/s';
    final charts = [
      chart('Processor', (row) => row.cpuPct, percent),
      chart('Memory', (row) => row.memPct, percent),
      chart('Download', (row) => row.netRx, speed),
      chart('Upload', (row) => row.netTx, speed),
      chart('Main disk', (row) => row.diskPct, percent),
      chart('Load average', (row) => row.load1, (v) => v.toStringAsFixed(2)),
      if (rows.where((row) => row.temp != null).length >= 2)
        chart(
          'Temperature',
          (row) => row.temp,
          (v) => '${v.toStringAsFixed(0)}°C',
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth >= 700
            ? (constraints.maxWidth - 12) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final chart in charts)
              SizedBox(width: width.floorToDouble(), child: chart),
          ],
        );
      },
    );
  }
}
