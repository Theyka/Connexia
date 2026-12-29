import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ssh/metrics_controller.dart';
import '../../../core/ssh/metrics_service.dart';
import '../../state/providers.dart';
import '../../theme/app_colors.dart';
import '../../utils/metrics_text.dart';
import '../kit.dart';
import '../side_panel.dart';
import 'metric_parts.dart';

/// What to show instead of a list that is not there (yet), or null.
Widget? _instead(
  MetricsController controller,
  String hostId,
  HostPoliciesState state, {
  required bool empty,
  required String offline,
}) {
  final pending = controller.cardsPending(hostId);
  if (empty) {
    if (pending &&
        controller.stateOf(hostId).pollState == HostPollState.error) {
      return Text(offline, style: cellText);
    }
    if (state.loading || pending) return const BusyBlock();
  }
  final error = state.error;
  return error == null ? null : Notice(error, kind: PillKind.bad);
}

/// Programs that run in the background, managed by systemd.
class ServicesCard extends ConsumerStatefulWidget {
  const ServicesCard({super.key, required this.hostId});

  final String hostId;

  @override
  ConsumerState<ServicesCard> createState() => _ServicesCardState();
}

class _ServicesCardState extends ConsumerState<ServicesCard> {
  final _search = TextEditingController();
  int _page = 0;
  int _pageSize = 10;

  /// The service that is being started or stopped.
  String? _busyUnit;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(ServiceInfo service, String action) async {
    final controller = ref.read(metricsControllerProvider);
    if (action == 'stop') {
      final confirmed = await confirmDanger(
        context,
        title: 'Stop ${service.unit}?',
        message:
            'Anything that uses it stops working until you start it again.',
        action: 'Stop',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _busyUnit = service.unit);
    final error = await controller.serviceAction(
      widget.hostId,
      service.unit,
      action,
    );
    if (!mounted) return;
    setState(() => _busyUnit = null);
    if (error != null) showMessage(context, error, seconds: 6);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(metricsControllerProvider);
    final state = controller.servicesOf(widget.hostId);
    final query = _search.text.trim().toLowerCase();
    final services = [
      for (final service in state.units)
        if ('${service.unit} ${service.description}'.toLowerCase().contains(
          query,
        ))
          service,
    ];
    final pages = math.max(1, (services.length / _pageSize).ceil());
    final page = math.min(_page, pages - 1);
    final instead = _instead(
      controller,
      widget.hostId,
      state,
      empty: state.units.isEmpty,
      offline:
          "Can't reach the server right now. Services will load as soon as it "
          'connects.',
    );
    return MetricCard(
      icon: Icons.settings,
      title: 'Services',
      help: 'Programs that run in the background, managed by systemd.',
      trailing: RefreshButton(
        tooltip: 'Refresh services',
        busy: state.loading,
        onRefresh: () => controller.loadServices(widget.hostId),
      ),
      children: [
        if (instead != null)
          instead
        else if (state.unsupported)
          Text(
            "This server doesn't use systemd, so services can't be managed "
            'from here.',
            style: cellText,
          )
        else if (state.units.isEmpty)
          Text('No services found.', style: cellText)
        else ...[
          SearchBox(
            controller: _search,
            hint: 'Search services',
            onChanged: (_) => setState(() => _page = 0),
          ),
          const SizedBox(height: 8),
          if (services.isEmpty)
            const NoResults()
          else ...[
            for (final service
                in services.skip(page * _pageSize).take(_pageSize))
              _row(service, state.loading || _busyUnit != null),
            const SizedBox(height: 8),
            _pager(services.length, page, pages),
          ],
        ],
      ],
    );
  }

  Widget _row(ServiceInfo service, bool busy) {
    final name = service.description.isEmpty
        ? service.unit
        : service.description;
    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: mediumWeight,
            color: AppColors.textPrimary,
          ),
        ),
        if (service.description.isNotEmpty)
          Text(
            service.unit,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: codeText.copyWith(fontSize: 12),
          ),
      ],
    );
    final status = Pill(
      switch (service.active) {
        'active' => 'Running',
        'inactive' => 'Stopped',
        'failed' => 'Failed',
        'activating' => 'Starting…',
        'deactivating' => 'Stopping…',
        final other => other,
      },
      kind: service.isFailed
          ? PillKind.bad
          : service.isRunning
          ? PillKind.ok
          : PillKind.plain,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (label, action)
            in service.isRunning
                ? const [('Restart', 'restart'), ('Stop', 'stop')]
                : const [('Start', 'start'), ('Enable', 'enable')])
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Tooltip(
              message: 'systemctl $action',
              child: OutlinedButton(
                style: smallButtonStyle(),
                onPressed: busy ? null : () => _run(service, action),
                child: Text(label),
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: constraints.maxWidth > 520
            ? Row(
                children: [
                  Expanded(child: names),
                  const SizedBox(width: 12),
                  status,
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 160,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: actions,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  names,
                  const SizedBox(height: 8),
                  Row(children: [status, const Spacer(), actions]),
                ],
              ),
      ),
    );
  }

  Widget _pager(int total, int page, int pages) {
    Widget go(IconData icon, String tooltip, int? target) => ToolButton(
      icon: icon,
      iconSize: 18,
      tooltip: tooltip,
      onTap: target == null ? null : () => setState(() => _page = target),
    );
    final back = page > 0;
    final forward = page < pages - 1;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        MenuButton<int>(
          tooltip: 'How many to show',
          options: const [
            (10, 'Show 10'),
            (20, 'Show 20'),
            (40, 'Show 40'),
            (80, 'Show 80'),
          ],
          value: _pageSize,
          onChanged: (size) => setState(() {
            // Stay at the services that are shown now.
            _page = page * _pageSize ~/ size;
            _pageSize = size;
          }),
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '${page * _pageSize + 1} to '
                '${math.min(total, (page + 1) * _pageSize)} of $total',
                style: cellText,
              ),
            ),
            go(Icons.first_page, 'First page', back ? 0 : null),
            go(Icons.chevron_left, 'Previous page', back ? page - 1 : null),
            Text('Page ${page + 1} of $pages', style: smallText),
            go(Icons.chevron_right, 'Next page', forward ? page + 1 : null),
            go(Icons.last_page, 'Last page', forward ? pages - 1 : null),
          ],
        ),
      ],
    );
  }
}

/// The commands that run on a schedule (crontab).
class TasksCard extends ConsumerWidget {
  const TasksCard({super.key, required this.hostId});

  final String hostId;

  Future<void> _write(
    BuildContext context,
    MetricsController controller,
    String crontab,
  ) async {
    final error = await controller.writeCron(hostId, crontab);
    if (error != null && context.mounted) {
      showMessage(context, 'Could not save the tasks: $error', seconds: 6);
    }
  }

  Future<void> _add(BuildContext context, MetricsController controller) async {
    final task = await showDialog<String>(
      context: context,
      builder: (_) => const _TaskDialog(),
    );
    if (task == null || !context.mounted) return;
    final now = controller.cronOf(hostId).crontab.trimRight();
    await _write(context, controller, now.isEmpty ? task : '$now\n$task');
  }

  Future<void> _delete(
    BuildContext context,
    MetricsController controller,
    int index,
    String what,
  ) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Delete task?',
      message: '"$what" will no longer run.',
    );
    if (!confirmed || !context.mounted) return;
    final lines = controller.cronOf(hostId).cronLines..removeAt(index);
    await _write(context, controller, lines.join('\n'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(metricsControllerProvider);
    final state = controller.cronOf(hostId);
    final lines = state.cronLines;
    final instead = _instead(
      controller,
      hostId,
      state,
      empty: lines.isEmpty,
      offline:
          "Can't reach the server right now. Scheduled tasks will load as soon "
          'as it connects.',
    );
    return MetricCard(
      icon: Icons.schedule,
      title: 'Scheduled tasks',
      help: 'Commands this user runs on a schedule (crontab).',
      trailing: RefreshButton(
        tooltip: 'Refresh scheduled tasks',
        busy: state.loading,
        onRefresh: () => controller.loadCron(hostId),
      ),
      children: instead != null
          ? [instead]
          : [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  style: smallButtonStyle(),
                  onPressed: () => _add(context, controller),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New task'),
                ),
              ),
              const SizedBox(height: 8),
              if (lines.isEmpty)
                Text('No scheduled tasks yet.', style: cellText),
              for (final (index, line) in lines.indexed)
                _row(context, controller, index, line, state.loading),
            ],
    );
  }

  Widget _row(
    BuildContext context,
    MetricsController controller,
    int index,
    String line,
    bool busy,
  ) {
    final comment = line.trimLeft().startsWith('#');
    final task = comment ? null : splitCronLine(line);
    final Widget text;
    if (task == null) {
      text = SelectableText(line, style: codeText);
    } else {
      final when = describeSchedule(task.$1);
      text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: when,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: mediumWeight,
                color: AppColors.textPrimary,
              ),
              children: [
                if (when != task.$1)
                  TextSpan(text: '   ${task.$1}', style: codeText),
              ],
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(task.$2, style: codeText),
        ],
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(child: text),
          if (!comment)
            ToolButton(
              icon: Icons.delete_outline,
              tooltip: 'Delete task',
              onTap: busy
                  ? null
                  : () => _delete(context, controller, index, task?.$2 ?? line),
            ),
        ],
      ),
    );
  }
}

/// Asks when to run what. Returns the line for the crontab.
class _TaskDialog extends StatefulWidget {
  const _TaskDialog();

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  static const _presets = [
    ('Every minute', '* * * * *'),
    ('Every hour', '0 * * * *'),
    ('Every midnight', '0 0 * * *'),
    ('Every Sunday', '0 0 * * 0'),
    ('Every month', '0 0 1 * *'),
  ];

  final _expression = TextEditingController();
  final _command = TextEditingController();
  String? _preset;
  bool _custom = false;

  String get _schedule => _custom ? _expression.text.trim() : _preset ?? '';

  @override
  void dispose() {
    _expression.dispose();
    _command.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final schedule = _schedule;
    final command = _command.text.trim();
    final when = describeSchedule(schedule);
    return OnCard(
      child: AlertDialog(
        title: const Text('New task'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('How often', style: smallText),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (label, expression) in _presets)
                      ChoicePill(
                        label: label,
                        selected: !_custom && _preset == expression,
                        onTap: () => setState(() {
                          _custom = false;
                          _preset = expression;
                        }),
                      ),
                    ChoicePill(
                      label: 'Custom',
                      selected: _custom,
                      onTap: () => setState(() => _custom = true),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                NoteText(
                  schedule.isEmpty
                      ? 'Choose how often it runs'
                      : when == schedule
                      ? when
                      : '$when ($schedule)',
                ),
                if (_custom) ...[
                  const SizedBox(height: 12),
                  AppTextField(
                    label: 'Schedule',
                    helper: 'Minute, hour, day, month, weekday',
                    hint: '30 4 * * 1',
                    controller: _expression,
                    mono: true,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                const SizedBox(height: 14),
                AppTextField(
                  label: 'Command',
                  hint: '/usr/local/bin/backup.sh',
                  controller: _command,
                  mono: true,
                  minLines: 3,
                  maxLines: 6,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: schedule.isEmpty || command.isEmpty
                ? null
                : () => Navigator.of(context).pop(
                    '$schedule ${command.replaceAll(RegExp(r'\s*\n\s*'), ' ')}',
                  ),
            child: const Text('Add task'),
          ),
        ],
      ),
    );
  }
}
