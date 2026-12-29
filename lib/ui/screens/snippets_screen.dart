import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_providers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../utils/context_menu.dart';
import '../widgets/band_selection.dart';
import '../widgets/card_anchor.dart';
import '../widgets/card_picking.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';
import '../widgets/slide_panel.dart';
import '../widgets/snippet_panel.dart';

class SnippetsScreen extends ConsumerStatefulWidget {
  const SnippetsScreen({super.key});

  @override
  ConsumerState<SnippetsScreen> createState() => _SnippetsScreenState();
}

class _SnippetsScreenState extends ConsumerState<SnippetsScreen>
    with BandSelection, CardPicking {
  final _search = TextEditingController();
  String _query = '';

  /// The request the panel was opened with; without an id it is a new snippet.
  SnippetEditorRequest? _editor;

  @override
  AppSection get pickSection => AppSection.snippets;

  @override
  List<MultiSelectAction> pickActions() => [
    MultiSelectAction(
      icon: Icons.delete_outline,
      label: 'Delete',
      danger: true,
      onTap: _deletePicked,
    ),
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _onRequest(ref.read(snippetEditorRequestProvider));
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _onRequest(SnippetEditorRequest? request) {
    if (request == null) return;
    // Terminals and remote desktops edit snippets in place.
    final section = ref.read(appSectionProvider);
    if (section == AppSection.terminals || section == AppSection.remotes) {
      return;
    }
    ref.read(snippetEditorRequestProvider.notifier).state = null;
    setState(() => _editor = request);
  }

  void _close() => setState(() => _editor = null);

  static int _compare(Snippet a, Snippet b, SnippetSort sort) {
    DateTime time(Snippet s) =>
        s.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return switch (sort) {
      SnippetSort.alphaAsc => a.title.toLowerCase().compareTo(
        b.title.toLowerCase(),
      ),
      SnippetSort.alphaDesc => b.title.toLowerCase().compareTo(
        a.title.toLowerCase(),
      ),
      SnippetSort.newest => time(b).compareTo(time(a)),
      SnippetSort.oldest => time(a).compareTo(time(b)),
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(snippetEditorRequestProvider, (_, next) => _onRequest(next));
    final loaded = ref.watch(scopedSnippetsProvider);
    if (loaded.hasError) {
      return EmptyPage(
        icon: Icons.error_outline,
        title: 'Could not load your snippets',
        message: '${loaded.error}',
      );
    }
    if (!loaded.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    final snippets = loaded.requireValue;
    final sort = ref.watch(snippetSortProvider);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final snippet in snippets)
        if (snippet.title.toLowerCase().contains(q) ||
            snippet.command.toLowerCase().contains(q))
          snippet,
    ]..sort((a, b) => _compare(a, b, sort));
    syncPicked([for (final snippet in shown) snippet.id]);

    final editor = _editor;
    final editing = snippets
        .where((snippet) => snippet.id == editor?.snippetId)
        .firstOrNull;
    final newButton = FilledButton.icon(
      onPressed: () => showSnippetEditor(ref),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('New snippet'),
    );

    const grid = CardGridDelegate(minWidth: 270, height: 188);
    final open =
        editor != null && (editor.snippetId == null || editing != null);
    anchorCards(panelOpen: open, edited: editing?.id);

    return PanelHost(
      onClose: _close,
      panel: !open
          ? null
          : SnippetEditorPanel(
              key: ValueKey(editor.snippetId),
              snippet: editing,
              onClose: _close,
            ),
      child: pickArea(
        AppPage(
          controller: pageScroll,
          anchor: cardAnchor,
          physics: bandScrollPhysics,
          title: 'Snippets',
          sub: 'Commands you can send to a terminal',
          actions: [newButton],
          search: SearchBox(
            controller: _search,
            hint: 'Search snippets',
            onChanged: (value) => setState(() => _query = value),
          ),
          filters: MenuButton(
            tooltip: 'Sort snippets',
            options: const [
              (SnippetSort.newest, 'Newest first'),
              (SnippetSort.oldest, 'Oldest first'),
              (SnippetSort.alphaAsc, 'Name, A to Z'),
              (SnippetSort.alphaDesc, 'Name, Z to A'),
            ],
            value: sort,
            onChanged: (value) =>
                ref.read(snippetSortProvider.notifier).state = value,
          ),
          slivers: [
            if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: snippets.isEmpty
                    ? EmptyPage(
                        icon: Icons.code,
                        title: 'No snippets yet',
                        message:
                            'Save commands you use often and run them in any '
                            'open session with one click.',
                        action: newButton,
                      )
                    : const NoResults(),
              )
            else
              SliverPadding(
                padding: AppPage.padding(context),
                sliver: AnchoredCards(
                  anchor: cardAnchor,
                  indexOf: (card) => shown.indexWhere((s) => s.id == card),
                  grid: grid,
                  sliver: SliverGrid.builder(
                    gridDelegate: grid,
                    itemCount: shown.length,
                    itemBuilder: (context, index) => _card(shown[index]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(Snippet snippet) {
    return HoverCard(
      key: bandCardKey(snippet.id),
      selected:
          multiSelected.contains(snippet.id) ||
          (multiSelected.isEmpty && _editor?.snippetId == snippet.id),
      padding: const EdgeInsets.fromLTRB(14, 14, 9, 11),
      onTap: () =>
          tapCard(snippet.id, () => showSnippetEditor(ref, snippet: snippet)),
      onMenu: (at) => _menu(snippet, at),
      onHover: (hovered) {
        final target = HoveredEditTarget(HoveredEditKind.snippet, snippet.id);
        final notifier = ref.read(hoveredEditTargetProvider.notifier);
        if (hovered) {
          notifier.state = target;
        } else if (notifier.state == target) {
          notifier.state = null;
        }
      },
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: CardText(snippet.title, null),
          ),
          const SizedBox(height: 11),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 5),
              child: CodeBox(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Text(
                  snippet.command,
                  maxLines: 4,
                  overflow: TextOverflow.clip,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Tooltip(
                message: 'Run in the open session',
                child: FilledButton.icon(
                  style: smallButtonStyle(),
                  onPressed: () => runSnippet(ref, snippet),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Run'),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: () => _copy(snippet),
                child: const Text('Copy'),
              ),
              const Spacer(),
              ToolButton(
                icon: Icons.edit_outlined,
                tooltip: 'Edit',
                onTap: () => showSnippetEditor(ref, snippet: snippet),
              ),
              MoreButton(onOpen: (at) => _menu(snippet, at)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _copy(Snippet snippet) =>
      copyText(context, snippet.command, 'Command copied');

  Future<void> _menu(Snippet snippet, Offset at) async {
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: const [
        AppMenuItem(value: 'run', icon: Icons.play_arrow, label: 'Run'),
        AppMenuItem(
          value: 'runAll',
          icon: Icons.playlist_play,
          label: 'Run in all sessions',
        ),
        AppMenuItem(
          value: 'paste',
          icon: Icons.content_paste,
          label: 'Paste without running',
        ),
        AppMenuItem(
          value: 'copy',
          icon: Icons.content_copy_outlined,
          label: 'Copy',
        ),
        AppMenuItem(
          value: 'view',
          icon: Icons.visibility_outlined,
          label: 'View full command',
        ),
        AppMenuItem(value: 'edit', icon: Icons.edit_outlined, label: 'Edit'),
        CardPicking.selectMenuItem,
        PopupMenuDivider(),
        AppMenuItem(
          value: 'delete',
          icon: Icons.delete_outline,
          label: 'Delete',
          danger: true,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'run':
        runSnippet(ref, snippet);
      case 'runAll':
        final count = ref
            .read(sessionManagerProvider)
            .runInAllConnected(snippet.command);
        showMessage(
          context,
          count == 0
              ? 'No open sessions'
              : 'Sent to ${plural(count, 'session')}',
        );
      case 'paste':
        _paste(snippet);
      case 'copy':
        await _copy(snippet);
      case 'view':
        await _view(snippet);
      case 'edit':
        showSnippetEditor(ref, snippet: snippet);
      case 'select':
        togglePicked(snippet.id);
      case 'delete':
        await askToDeleteSnippet(ref, snippet);
    }
  }

  void _paste(Snippet snippet) {
    if (!ref
        .read(sessionManagerProvider)
        .pasteToActiveSession(snippet.command)) {
      showMessage(context, 'No open sessions');
      return;
    }
    ref.read(appSectionProvider.notifier).state = AppSection.terminals;
    ref.read(liveSessionViewProvider.notifier).state = true;
  }

  Future<void> _view(Snippet snippet) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(snippet.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 520,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            child: CodeBox(child: SelectableText(snippet.command)),
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            _copy(snippet);
          },
          icon: const Icon(Icons.content_copy_outlined, size: 16),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _deletePicked() async {
    final ids = multiSelected.toList();
    if (ids.isEmpty) return;
    final confirmed = await confirmDanger(
      context,
      title: 'Delete snippets?',
      message:
          'Delete ${plural(ids.length, 'snippet')}? This cannot be undone.',
    );
    if (!confirmed) return;
    final db = ref.read(appDatabaseProvider);
    for (final id in ids) {
      await db.deleteSnippet(id);
    }
    if (mounted) clearPicked();
  }
}
