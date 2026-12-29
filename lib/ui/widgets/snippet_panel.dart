import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_controller.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import 'kit.dart';
import 'side_panel.dart';

void showSnippetEditor(WidgetRef ref, {Snippet? snippet}) {
  ref.read(snippetEditorRequestProvider.notifier).state = SnippetEditorRequest(
    snippetId: snippet?.id,
  );
}

/// Runs the snippet in the terminal that was used last and goes there.
void runSnippet(WidgetRef ref, Snippet snippet) {
  final manager = ref.read(sessionManagerProvider);
  if (!manager.runInActiveSession(snippet.command)) {
    showMessage(
      ref.context,
      'Connect to a host first, then run the snippet there.',
      seconds: 4,
    );
    return;
  }
  final session = manager.sessions
      .where((session) => session.id == manager.activeSessionId)
      .firstOrNull;
  ref.read(appSectionProvider.notifier).state = AppSection.terminals;
  ref.read(liveSessionViewProvider.notifier).state = true;
  showMessage(ref.context, 'Sent to ${session?.label ?? 'the terminal'}');
}

Future<void> askToDeleteSnippet(WidgetRef ref, Snippet snippet) async {
  final confirmed = await confirmDanger(
    ref.context,
    title: 'Delete snippet?',
    message: 'Delete "${snippet.title}"? This cannot be undone.',
  );
  if (confirmed) {
    await ref.read(appDatabaseProvider).deleteSnippet(snippet.id);
  }
}

/// The form for a snippet; without a [snippet] it makes a new one.
class SnippetEditorPanel extends ConsumerStatefulWidget {
  const SnippetEditorPanel({super.key, this.snippet, required this.onClose});

  final Snippet? snippet;
  final VoidCallback onClose;

  @override
  ConsumerState<SnippetEditorPanel> createState() => _SnippetEditorPanelState();
}

class _SnippetEditorPanelState extends ConsumerState<SnippetEditorPanel> {
  late final _title = TextEditingController(text: widget.snippet?.title);
  late final _command = TextEditingController(text: widget.snippet?.command);
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _command.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final command = _command.text.trim();
    if (command.isEmpty) {
      setState(() => _error = 'Enter a command');
      return;
    }
    var title = _title.text.trim();
    if (title.isEmpty) {
      title = command.split('\n').first.trim();
      if (title.length > 40) title = '${title.substring(0, 40)}…';
    }

    final snippet = widget.snippet;
    await ref
        .read(appDatabaseProvider)
        .upsertSnippet(
          SnippetsCompanion(
            id: Value(snippet?.id ?? const Uuid().v4()),
            workspaceId: snippet != null
                ? const Value.absent()
                : Value(ref.read(activeWorkspaceIdProvider)),
            title: Value(title),
            command: Value(command),
            createdAt: Value(snippet?.createdAt ?? DateTime.now()),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final snippet = widget.snippet;
    return SidePanel(
      tile: const IconTile(Icons.code),
      title: snippet == null ? 'New snippet' : 'Edit snippet',
      subtitle: 'Run it in any open session',
      draft: () => [_title.text, _command.text],
      onClose: widget.onClose,
      footer: [
        if (snippet == null)
          OutlinedButton(onPressed: widget.onClose, child: const Text('Cancel'))
        else
          PanelDeleteButton(
            tooltip: 'Delete snippet',
            onTap: () => askToDeleteSnippet(ref, snippet),
          ),
        FilledButton(onPressed: _save, child: const Text('Save snippet')),
      ],
      children: [
        PanelStep(
          first: true,
          children: [
            AppTextField(
              label: 'Name',
              optional: true,
              hint: 'Disk usage',
              controller: _title,
              autofocus: !isPhone(context),
            ),
            const SizedBox(height: 12),
            AppTextField(
              label: 'Command',
              hint: 'df -h | sort -k5 -r',
              controller: _command,
              mono: true,
              minLines: 12,
              maxLines: 24,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
            ),
          ],
        ),
      ],
    );
  }
}
