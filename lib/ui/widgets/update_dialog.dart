import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../core/update/app_version.dart';
import '../../core/update/update_controller.dart';
import '../theme/app_colors.dart';
import 'kit.dart';
import 'markdown_text.dart';
import 'settings_box.dart';

/// Where mobile users go to download the new build.
const String _websiteUrl = 'https://connexia.run/#downloads';

/// Shows the "update available" dialog. Used both by the automatic startup
/// check and by the button in Settings > About.
Future<void> showUpdateDialog(BuildContext context, {bool startup = false}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _UpdateDialog(startup: startup),
  );
}

class _UpdateDialog extends ConsumerStatefulWidget {
  final bool startup;

  const _UpdateDialog({required this.startup});

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(updateControllerProvider);

    return AlertDialog(
      title: const Text('Update available'),
      content: SizedBox(width: 420, child: _buildContent(state)),
      actions: _buildActions(state),
    );
  }

  Widget _buildContent(UpdateState state) {
    final release = state.release;
    final notes = release == null ? '' : _cleanNotes(release.notes);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          release == null
              ? 'A newer version of Connexia is available.'
              : 'Connexia ${release.version} is available. '
                    '${_youAreOn()}',
          style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
        ),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          _NotesBox(notes: notes),
        ],
        if (state.phase == UpdatePhase.downloading) ...[
          const SizedBox(height: 16),
          _DownloadProgress(progress: state.progress ?? 0),
        ],
        if (state.phase == UpdatePhase.ready) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                size: 16,
                color: AppColors.success,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Downloaded ${state.downloadedPath == null ? '' : p.basename(state.downloadedPath!)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (Platform.isMacOS || Platform.isWindows) ...[
            const SizedBox(height: 10),
            Text(
              Platform.isMacOS
                  ? 'Connexia will quit so the installer can replace it. '
                        'Drag connexia onto Applications to finish.'
                  : 'Connexia will quit so the installer can replace it.',
              style: TextStyle(fontSize: 12, color: AppColors.textFaint),
            ),
          ],
        ],
        if (state.phase == UpdatePhase.error) ...[
          const SizedBox(height: 14),
          Text(
            state.error ?? 'Something went wrong.',
            style: TextStyle(fontSize: 12.5, color: AppColors.danger),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildActions(UpdateState state) {
    final notifier = ref.read(updateControllerProvider.notifier);

    switch (state.phase) {
      case UpdatePhase.downloading:
        return [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Hide'),
          ),
        ];
      case UpdatePhase.ready:
        return [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => _installDesktop(context, ref),
            child: const Text('Install now'),
          ),
        ];
      case UpdatePhase.error:
        return [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => notifier.check(),
            child: const Text('Try again'),
          ),
        ];
      case UpdatePhase.idle:
      case UpdatePhase.checking:
      case UpdatePhase.upToDate:
        return [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ];
      case UpdatePhase.available:
        return [
          if (widget.startup)
            OutlinedButton(
              onPressed: () async {
                await notifier.skipVersion();
                if (!mounted) return;
                Navigator.of(context).pop();
              },
              child: const Text('Skip this version'),
            ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () {
              if (UpdateController.isMobile) {
                _openWebsite();
                Navigator.of(context).pop();
              } else {
                notifier.download();
              }
            },
            child: Text(
              UpdateController.isMobile ? 'Update' : 'Download and install',
            ),
          ),
        ];
    }
  }

  static String _youAreOn() {
    if (AppVersion.parse(AppVersion.name) == null) {
      return 'You are running an unreleased build.';
    }
    return 'You are running v${AppVersion.name}.';
  }
}

class _NotesBox extends StatelessWidget {
  final String notes;

  const _NotesBox({required this.notes});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 200),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.code,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: SingleChildScrollView(
        child: MarkdownText(
          notes,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  final double progress;

  const _DownloadProgress({required this.progress});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: AppColors.track,
            color: AppColors.chart,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Downloading, ${(progress * 100).round()}%',
          style: TextStyle(fontSize: 12, color: AppColors.textFaint),
        ),
      ],
    );
  }
}

/// Opens the downloaded installer/file and quits so it can replace the running
/// app. Both Windows and macOS refuse to overwrite a bundle that is in use, so
/// we hand off to the installer and then exit.
Future<void> _installDesktop(BuildContext context, WidgetRef ref) async {
  await ref.read(updateControllerProvider.notifier).openDownloaded();

  // On Windows the installer must replace the running .exe, and on macOS the
  // running bundle must quit before the new app can be dragged onto it. Give
  // the OS a moment to bring the installer up first.
  if (!Platform.isWindows && !Platform.isMacOS) return;
  await Future.delayed(const Duration(seconds: 1));
  exit(0);
}

Future<void> _openWebsite() async {
  try {
    await launchUrl(
      Uri.parse(_websiteUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
}

/// Strips the GitHub release's download table and badges so only the human
/// readable notes remain.
String _cleanNotes(String notes) {
  final kept = <String>[];
  for (final line in notes.split('\n')) {
    final trimmed = line.trimRight();
    if (trimmed.startsWith('|')) continue;
    if (trimmed.startsWith('![')) continue;
    kept.add(trimmed);
  }
  var text = kept.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  if (text.length > 2000) text = '${text.substring(0, 2000)}…';
  return text;
}

/// Settings > About: whether there is a newer version.
class UpdateRow extends ConsumerWidget {
  const UpdateRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final notifier = ref.read(updateControllerProvider.notifier);
    final version = state.release?.version;
    final percent = ((state.progress ?? 0) * 100).round();
    final (note, action, onPressed) = switch (state.phase) {
      UpdatePhase.idle => (
        'See if there is a newer version',
        'Check',
        notifier.check,
      ),
      UpdatePhase.checking => ('Checking', 'Check', null),
      UpdatePhase.upToDate => (
        'You have the newest version',
        'Check',
        notifier.check,
      ),
      UpdatePhase.available => (
        'Connexia $version is available',
        'Update',
        () => showUpdateDialog(context),
      ),
      UpdatePhase.downloading => (
        'Downloading, $percent%',
        'Details',
        () => showUpdateDialog(context),
      ),
      UpdatePhase.ready => (
        'Connexia $version is ready to install',
        'Install',
        () => _installDesktop(context, ref),
      ),
      UpdatePhase.error => (
        state.error ?? 'Could not check for updates',
        'Try again',
        notifier.check,
      ),
    };
    final main =
        state.phase == UpdatePhase.available ||
        state.phase == UpdatePhase.ready;
    return SettingsRow(
      title: 'Updates',
      note: note,
      trailing: [
        main
            ? FilledButton(
                style: smallButtonStyle(),
                onPressed: onPressed,
                child: Text(action),
              )
            : OutlinedButton(
                style: smallButtonStyle(),
                onPressed: onPressed,
                child: Text(action),
              ),
      ],
    );
  }
}
