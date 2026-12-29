import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/formats.dart';
import 'kit.dart';
import 'settings_box.dart';
import 'side_panel.dart';

/// The rows of a table are counted under its name in the database.
const _totals = [
  ('hosts', 'Hosts'),
  ('groups', 'Groups'),
  ('identities', 'Keys'),
  ('snippets', 'Snippets'),
  ('known_hosts', 'Known hosts'),
  ('session_logs', 'Logged sessions'),
];

/// What an export can hold: the name in the file, on screen, and for one.
const _exports = [
  ('hosts', 'Hosts', 'host'),
  ('groups', 'Groups', 'group'),
  ('keys', 'SSH keys', 'key'),
  ('snippets', 'Snippets', 'snippet'),
  ('knownHosts', 'Known hosts', 'known host'),
];

/// Settings > Your data: how much there is, where it is, and the export.
class DatabaseSettingsPanel extends ConsumerStatefulWidget {
  const DatabaseSettingsPanel({super.key});

  @override
  ConsumerState<DatabaseSettingsPanel> createState() =>
      _DatabaseSettingsPanelState();
}

class _DatabaseSettingsPanelState extends ConsumerState<DatabaseSettingsPanel> {
  String? _path;
  int _bytes = 0;
  Map<String, int> _rows = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final rows = await db.tableRowCounts();
      final path = await db.databaseFilePath();
      var bytes = 0;
      // Recent changes are in a second file until they are merged.
      for (final file in [File(path), File('$path-wal')]) {
        if (file.existsSync()) bytes += file.lengthSync();
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        _rows = rows;
        _path = path;
        _bytes = bytes;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<List<Map<String, dynamic>>> _exportItems(String id) async {
    final db = ref.read(appDatabaseProvider);
    return switch (id) {
      'hosts' => [for (final host in await db.allHosts()) host.toJson()],
      'groups' => [for (final group in await db.allGroups()) group.toJson()],
      'keys' => [for (final key in await db.allIdentities()) key.toJson()],
      'snippets' => [for (final s in await db.allSnippets()) s.toJson()],
      'knownHosts' => [for (final k in await db.allKnownHosts()) k.toJson()],
      _ => throw ArgumentError(id),
    };
  }

  Future<void> _export() async {
    final parts = await showDialog<Set<String>>(
      context: context,
      builder: (_) => const _ExportDialog(),
    );
    if (parts == null || parts.isEmpty || !mounted) return;
    final now = DateTime.now();
    try {
      final data = <String, dynamic>{
        'app': 'connexia',
        'formatVersion': 1,
        'exportedAt': now.toIso8601String(),
      };
      final counts = <String>[];
      for (final (id, _, one) in _exports) {
        if (!parts.contains(id)) continue;
        final items = await _exportItems(id);
        data[id] = items;
        counts.add(plural(items.length, one));
      }
      final json = const JsonEncoder.withIndent('  ').convert(data);
      final stamp = formatSecond(now).replaceAll(RegExp('[-:]'), '');
      final fileName = 'connexia_export_${stamp.replaceAll(' ', '_')}.json';
      // On a phone the picker writes the file itself.
      final isMobile = Platform.isAndroid || Platform.isIOS;
      final path = await FilePicker.saveFile(
        dialogTitle: 'Export',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: isMobile ? utf8.encode(json) : null,
      );
      if (path == null) return;
      if (!isMobile) await File(path).writeAsString(json);
      if (!mounted) return;
      showMessage(
        context,
        'Exported ${counts.join(', ')} to ${isMobile ? fileName : path}',
        seconds: 6,
      );
    } catch (e) {
      if (mounted) showMessage(context, 'Could not export: $e', seconds: 6);
    }
  }

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Notice(_error!, kind: PillKind.bad),
          const SizedBox(height: 12),
        ],
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const CardGridDelegate(minWidth: 130, height: 76),
          children: [
            for (final (table, label) in _totals)
              _Total(label: label, count: _rows[table]),
          ],
        ),
        const SizedBox(height: 12),
        SettingsBox(
          children: [
            SettingsRow(
              title: 'Database on this device',
              note: path == null ? null : '${_size(_bytes)}, $path',
              trailing: [
                ToolButton(
                  icon: Icons.content_copy_outlined,
                  tooltip: 'Copy path',
                  onTap: path == null
                      ? null
                      : () => copyText(context, path, 'Path copied'),
                ),
                ToolButton(
                  icon: Icons.refresh,
                  iconSize: 18,
                  tooltip: 'Load it again',
                  onTap: _load,
                ),
              ],
            ),
            SettingsRow(
              title: 'Export',
              note: 'Save your hosts, keys and snippets as a file',
              trailing: [
                OutlinedButton(
                  style: smallButtonStyle(),
                  onPressed: _export,
                  child: const Text('Export'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        const NoteText('Passwords and private keys are stored encrypted.'),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.count});

  final String label;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          Text(
            count?.toString() ?? '',
            style: TextStyle(
              fontSize: 22,
              height: 1.3,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.66,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog();

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _picked = {for (final (id, _, _) in _exports) id};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Export'),
      content: SizedBox(
        width: 360,
        child: OnCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const NoteText('Choose what goes in the file.'),
              const SizedBox(height: 8),
              for (final (id, label, _) in _exports)
                CheckRow(
                  label: label,
                  value: _picked.contains(id),
                  onChanged: (on) =>
                      setState(() => on ? _picked.add(id) : _picked.remove(id)),
                ),
              const SizedBox(height: 6),
              const NoteText(
                'Passwords and private keys stay encrypted in the file.',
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
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.of(context).pop(_picked),
          child: const Text('Export'),
        ),
      ],
    );
  }
}
