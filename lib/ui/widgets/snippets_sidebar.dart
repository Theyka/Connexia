import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_providers.dart';
import '../screens/snippets_screen.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';

/// Something the current section can do with a snippet, such as running it.
class SnippetAction {
  final IconData icon;
  final String label;

  /// Also shows the action as a button on the row, with this tooltip.
  final String? tooltip;
  final ValueChanged<Snippet> onSelected;

  const SnippetAction({
    required this.icon,
    required this.label,
    this.tooltip,
    required this.onSelected,
  });
}

/// Lets a section with a [SnippetsSidebar] edit snippets without leaving it.
mixin SnippetEditorHost<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? _editSnippetId;
  bool _creatingSnippet = false;

  /// The editor to show over the section, or null while it is closed.
  ///
  /// Every section stays mounted, so only the one on screen may react to an
  /// edit request.
  List<Widget>? watchSnippetEditor(AppSection section) {
    ref.listen<SnippetEditorRequest?>(snippetEditorRequestProvider, (_, next) {
      if (next == null || ref.read(appSectionProvider) != section) return;
      ref.read(snippetEditorRequestProvider.notifier).state = null;
      setState(() {
        _creatingSnippet = next.snippetId == null;
        _editSnippetId = next.snippetId;
      });
    });

    Snippet? editing;
    if (_editSnippetId != null) {
      for (final snippet
          in ref.watch(scopedSnippetsProvider).value ?? const <Snippet>[]) {
        if (snippet.id == _editSnippetId) editing = snippet;
      }
    }
    if (!_creatingSnippet && editing == null) return null;

    void close() => setState(() {
      _editSnippetId = null;
      _creatingSnippet = false;
    });
    return [
      Positioned.fill(
        child: GestureDetector(
          onTap: close,
          child: const ColoredBox(color: Color(0x66000000)),
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        bottom: 0,
        child: SnippetEditorPanel(
          snippet: editing,
          creating: _creatingSnippet,
          onClose: close,
        ),
      ),
    ];
  }
}

class SnippetsSidebar extends ConsumerWidget {
  /// What can be done with a snippet here. Tapping a row runs the first one.
  final List<SnippetAction> actions;

  final List<Widget> headerActions;
  final Widget? footer;

  const SnippetsSidebar({
    super.key,
    required this.actions,
    this.headerActions = const [],
    this.footer,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snippets = ref.watch(scopedSnippetsProvider);

    return Container(
      width: 320,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(left: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Row(
              children: [
                Icon(Icons.code, size: 16, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Snippets',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                for (final action in headerActions) ...[
                  action,
                  const SizedBox(width: 6),
                ],
                SidebarIconButton(
                  icon: Icons.add,
                  tooltip: 'New snippet',
                  onTap: () => showSnippetEditor(ref),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: snippets.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (e, _) => Center(
                child: Text(
                  'Error: $e',
                  style: const TextStyle(fontSize: 12, color: AppColors.danger),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return _NoSnippets(onCreate: () => showSnippetEditor(ref));
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final snippet = items[index];
                    return _SnippetRow(
                      snippet: snippet,
                      actions: actions,
                      onEdit: () => showSnippetEditor(ref, snippet: snippet),
                      onCopy: () => _copySnippet(context, ref, snippet),
                      onDelete: () => _deleteSnippet(context, ref, snippet),
                    );
                  },
                );
              },
            ),
          ),
          ?footer,
        ],
      ),
    );
  }

  Future<void> _copySnippet(
    BuildContext context,
    WidgetRef ref,
    Snippet snippet,
  ) async {
    await Clipboard.setData(ClipboardData(text: snippet.command));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Command copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _deleteSnippet(
    BuildContext context,
    WidgetRef ref,
    Snippet snippet,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete snippet?'),
        content: Text('Delete "${snippet.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(appDatabaseProvider).deleteSnippet(snippet.id);
    }
  }
}

class _NoSnippets extends StatelessWidget {
  final VoidCallback onCreate;

  const _NoSnippets({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.code, size: 30, color: AppColors.textFaint),
            const SizedBox(height: 12),
            const Text(
              'No snippets yet',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Save reusable commands and send them to any session.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('New snippet'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SnippetRow extends StatefulWidget {
  final Snippet snippet;
  final List<SnippetAction> actions;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  const _SnippetRow({
    required this.snippet,
    required this.actions,
    required this.onEdit,
    required this.onCopy,
    required this.onDelete,
  });

  @override
  State<_SnippetRow> createState() => _SnippetRowState();
}

class _SnippetRowState extends State<_SnippetRow> {
  bool _hovered = false;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final command = widget.snippet.command;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: () => widget.actions.first.onSelected(widget.snippet),
        onSecondaryTapDown: (details) =>
            _showContextMenu(context, details.globalPosition),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          color: _hovered ? AppColors.surfaceAlt : Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.snippet.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (!_expanded) ...[
                              const SizedBox(height: 2),
                              Text(
                                command.replaceAll('\n', ' '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'JetBrainsMono',
                                  color: AppColors.textFaint,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),

                  Positioned(
                    top: 0,
                    right: 0,
                    child: AnimatedOpacity(
                      opacity: _hovered ? 1 : 0,
                      duration: const Duration(milliseconds: 120),
                      child: IgnorePointer(
                        ignoring: !_hovered,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              stops: const [0.0, 0.4, 1.0],
                              colors: [
                                AppColors.surfaceAlt.withValues(alpha: 0),
                                AppColors.surfaceAlt.withValues(alpha: 0.6),
                                AppColors.surfaceAlt,
                              ],
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(width: 4),
                              for (final action in widget.actions)
                                if (action.tooltip != null)
                                  SidebarIconButton(
                                    icon: action.icon,
                                    tooltip: action.tooltip!,
                                    onTap: () =>
                                        action.onSelected(widget.snippet),
                                  ),
                              SidebarIconButton(
                                icon: _expanded
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                tooltip: _expanded
                                    ? 'Collapse'
                                    : 'View full command',
                                onTap: () =>
                                    setState(() => _expanded = !_expanded),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_expanded)
                Container(
                  constraints: const BoxConstraints(maxHeight: 220),
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      command,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        fontFamily: 'JetBrainsMono',
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    PopupMenuItem<Object> item(SnippetAction action) => PopupMenuItem(
      value: action,
      child: _SidebarMenuItem(icon: action.icon, label: action.label),
    );

    final action = await showContextMenuAt<Object>(
      context: context,
      globalPosition: position,
      items: [
        item(widget.actions.first),
        const PopupMenuItem(
          value: 'edit',
          child: _SidebarMenuItem(icon: Icons.edit_outlined, label: 'Edit'),
        ),
        for (final action in widget.actions.skip(1)) item(action),
        const PopupMenuItem(
          value: 'copy',
          child: _SidebarMenuItem(
            icon: Icons.copy_outlined,
            label: 'Copy to clipboard',
          ),
        ),
        const PopupMenuItem(
          value: 'viewMore',
          child: _SidebarMenuItem(
            icon: Icons.visibility_outlined,
            label: 'View more',
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: _SidebarMenuItem(
            icon: Icons.delete_outline,
            label: 'Delete',
            danger: true,
          ),
        ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case final SnippetAction action:
        action.onSelected(widget.snippet);
      case 'edit':
        widget.onEdit();
      case 'copy':
        widget.onCopy();
      case 'viewMore':
        setState(() => _expanded = !_expanded);
      case 'delete':
        widget.onDelete();
    }
  }
}

class _SidebarMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool danger;

  const _SidebarMenuItem({
    required this.icon,
    required this.label,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 16,
          color: danger ? AppColors.danger : AppColors.accent,
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: danger ? AppColors.danger : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class SidebarIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const SidebarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<SidebarIconButton> createState() => _SidebarIconButtonState();
}

class _SidebarIconButtonState extends State<SidebarIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: _hovered ? AppColors.cardHover : AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _hovered ? AppColors.borderStrong : AppColors.border,
              ),
            ),
            child: Icon(widget.icon, size: 16, color: AppColors.textSecondary),
          ),
        ),
      ),
    );
  }
}
