import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_providers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import 'kit.dart';
import 'slide_panel.dart';
import 'snippet_panel.dart';

/// Something the current section can do with a snippet, such as running it.
class SnippetAction {
  const SnippetAction({
    required this.icon,
    required this.label,
    this.button,
    required this.onSelected,
  });

  final IconData icon;
  final String label;

  /// Also shows the action as a button with this text below the snippet.
  final String? button;
  final ValueChanged<Snippet> onSelected;
}

/// Lets a section with a [SnippetsSidebar] edit snippets without leaving it.
mixin SnippetEditorHost<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? _editSnippetId;
  bool _creatingSnippet = false;

  void _closeSnippetEditor() => setState(() {
    _editSnippetId = null;
    _creatingSnippet = false;
  });

  /// Where the editor slides in, over the whole section. [editor] is what
  /// [watchSnippetEditor] returned.
  Widget snippetEditorLayer(Widget? editor) => Positioned.fill(
    child: SlidePanel(
      panel: editor,
      width: 348,
      dim: true,
      onClose: _closeSnippetEditor,
    ),
  );

  /// The editor to show over the section, or null while it is closed.
  ///
  /// Every section stays mounted, so only the one on screen may react to an
  /// edit request.
  Widget? watchSnippetEditor(AppSection section) {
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

    return SnippetEditorPanel(
      key: ValueKey(_editSnippetId),
      snippet: editing,
      onClose: _closeSnippetEditor,
    );
  }
}

/// Shows [sidebar] next to a session, or on top of it on a phone.
class BesideSnippets extends StatelessWidget {
  const BesideSnippets({super.key, required this.child, required this.sidebar});

  final Widget child;
  final Widget? sidebar;

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    return Stack(
      children: [
        Positioned.fill(
          right: sidebar == null || phone ? 0 : 300,
          child: child,
        ),
        Positioned.fill(child: SlidePanel(panel: sidebar, width: 300)),
      ],
    );
  }
}

class SnippetsSidebar extends ConsumerStatefulWidget {
  const SnippetsSidebar({
    super.key,
    required this.actions,
    this.headerActions = const [],
    this.footer,
  });

  /// What can be done with a snippet here.
  final List<SnippetAction> actions;

  final List<Widget> headerActions;
  final Widget? footer;

  @override
  ConsumerState<SnippetsSidebar> createState() => _SnippetsSidebarState();
}

class _SnippetsSidebarState extends ConsumerState<SnippetsSidebar> {
  final _search = TextEditingController();

  /// The snippets whose whole command is shown.
  final _open = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(Snippet snippet) => setState(() {
    if (!_open.remove(snippet.id)) _open.add(snippet.id);
  });

  Future<void> _showMenu(Snippet snippet, Offset position) async {
    final run = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        for (final action in widget.actions)
          AppMenuItem(
            value: () => action.onSelected(snippet),
            icon: action.icon,
            label: action.label,
          ),
        AppMenuItem(
          value: () => copyText(context, snippet.command, 'Command copied'),
          icon: Icons.copy_outlined,
          label: 'Copy',
        ),
        AppMenuItem(
          value: () => showSnippetEditor(ref, snippet: snippet),
          icon: Icons.edit_outlined,
          label: 'Edit',
        ),
        const PopupMenuDivider(),
        AppMenuItem(
          value: () => askToDeleteSnippet(ref, snippet),
          icon: Icons.delete_outline,
          label: 'Delete',
          danger: true,
        ),
      ],
    );
    if (run != null && mounted) run();
  }

  @override
  Widget build(BuildContext context) {
    final snippets = ref.watch(scopedSnippetsProvider);
    return Material(
      color: AppColors.canvas,
      shape: isPhone(context)
          ? null
          : Border(left: BorderSide(color: AppColors.borderStrong)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Snippets',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.24,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                ...widget.headerActions,
                ToolButton(
                  icon: Icons.add,
                  iconSize: 18,
                  tooltip: 'New snippet',
                  onTap: () => showSnippetEditor(ref),
                ),
                ToolButton(
                  icon: Icons.close,
                  tooltip: 'Hide snippets',
                  onTap: () =>
                      ref.read(terminalSnippetsOpenProvider.notifier).state =
                          false,
                ),
              ],
            ),
          ),
          Expanded(
            child: snippets.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(14),
                child: Notice(
                  'Could not read your snippets: $e',
                  kind: PillKind.bad,
                ),
              ),
              data: _list,
            ),
          ),
          ?widget.footer,
        ],
      ),
    );
  }

  Widget _list(List<Snippet> snippets) {
    if (snippets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 30),
        child: Column(
          children: [
            Text(
              'Save commands you use often and run them here with one click.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => showSnippetEditor(ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New snippet'),
            ),
          ],
        ),
      );
    }
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final snippet in snippets)
        if ('${snippet.title}\n${snippet.command}'.toLowerCase().contains(
          query,
        ))
          snippet,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: SearchBox(
            controller: _search,
            hint: 'Search snippets',
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const NoResults()
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) => _card(shown[index]),
                ),
        ),
      ],
    );
  }

  Widget _card(Snippet snippet) {
    final open = _open.contains(snippet.id);
    final buttons = [
      for (final action in widget.actions)
        if (action.button != null) action,
    ];
    return GestureDetector(
      onSecondaryTapUp: (details) => _showMenu(snippet, details.globalPosition),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: AppColors.border),
        ),
        child: OnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      snippet.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  MoreButton(
                    tooltip: 'More for ${snippet.title}',
                    onOpen: (position) => _showMenu(snippet, position),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Tooltip(
                message: open ? 'Show less' : 'Show the full command',
                waitDuration: const Duration(milliseconds: 900),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => _toggle(snippet),
                    child: CodeBox(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Text(
                        snippet.command,
                        maxLines: open ? null : 2,
                        overflow: open ? null : TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (index, action) in buttons.indexed)
                    Tooltip(
                      message: action.label,
                      child: index == 0
                          ? FilledButton.icon(
                              style: smallButtonStyle(),
                              onPressed: () => action.onSelected(snippet),
                              icon: Icon(action.icon, size: 15),
                              label: Text(action.button!),
                            )
                          : OutlinedButton(
                              style: smallButtonStyle(),
                              onPressed: () => action.onSelected(snippet),
                              child: Text(action.button!),
                            ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
