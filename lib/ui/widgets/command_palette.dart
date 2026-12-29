import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_providers.dart';
import '../state/connection_helpers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/host_icons.dart';
import 'kit.dart';
import 'snippet_panel.dart';

bool _open = false;

/// Find a host and connect, go to a page or run a snippet, all from one box.
Future<void> showCommandPalette(WidgetRef ref) async {
  if (_open) return;
  _open = true;
  final context = ref.context;
  try {
    final run = await showDialog<VoidCallback>(
      context: context,
      barrierColor: AppColors.barrier,
      builder: (_) => _Palette(owner: ref),
    );
    run?.call();
  } finally {
    _open = false;
  }
}

class _Item {
  const _Item({
    required this.group,
    required this.icon,
    this.color,
    required this.title,
    this.sub,
    required this.hint,
    required this.run,
  });

  final String group;
  final IconData icon;
  final Color? color;
  final String title;
  final String? sub;
  final String hint;
  final VoidCallback run;
}

class _Palette extends ConsumerStatefulWidget {
  const _Palette({required this.owner});

  /// The palette is gone when its choice runs, so that uses the owner's ref.
  final WidgetRef owner;

  @override
  ConsumerState<_Palette> createState() => _PaletteState();
}

class _PaletteState extends ConsumerState<_Palette> {
  static const _limit = 6;

  final _query = TextEditingController();
  final _activeKey = GlobalKey();
  int _active = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _go(AppSection section) =>
      widget.owner.read(appSectionProvider.notifier).state = section;

  List<_Item> _find() {
    final q = _query.text.trim().toLowerCase();
    bool has(List<String> values) =>
        values.any((value) => value.toLowerCase().contains(q));

    final groups = ref.watch(scopedGroupsProvider).valueOrNull ?? const [];
    final hosts = [
      for (final host
          in ref.watch(scopedHostsProvider).valueOrNull ?? const <Host>[])
        if (has([host.name, host.address, host.username, host.tags])) host,
    ];
    final never = DateTime(1970);
    hosts.sort(
      (a, b) => (b.lastConnected ?? never).compareTo(a.lastConnected ?? never),
    );
    return [
      for (final host in hosts.take(q.isEmpty ? _limit : 20))
        _Item(
          group: q.isEmpty ? 'Recent hosts' : 'Hosts',
          icon: hostIcon(host),
          color: hostColor(host, groups),
          title: host.name,
          sub: hostLogin(host),
          hint: 'Connect',
          run: () => connectSavedHost(
            appNavigatorKey.currentContext ?? widget.owner.context,
            widget.owner,
            host,
          ),
        ),
      for (final section in const [...sidebarSections, AppSection.settings])
        if (has([section.label]))
          _Item(
            group: 'Go to',
            icon: section.icon,
            title: section.label,
            hint: 'Open',
            run: () => _go(section),
          ),
      if (q.isNotEmpty)
        for (final snippet
            in (ref.watch(scopedSnippetsProvider).valueOrNull ??
                    const <Snippet>[])
                .where((s) => has([s.title, s.command]))
                .take(_limit))
          _Item(
            group: 'Snippets',
            icon: Icons.code,
            title: snippet.title,
            sub: snippet.command.replaceAll('\n', ' '),
            hint: 'Run',
            run: () => runSnippet(widget.owner, snippet),
          ),
    ];
  }

  void _mark(int index) {
    setState(() => _active = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _activeKey.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _find();
    final active = items.isEmpty ? 0 : min(_active, items.length - 1);
    final size = MediaQuery.sizeOf(context);

    void choose(_Item item) => Navigator.of(context).pop(item.run);
    void step(int by) {
      if (items.isNotEmpty) _mark((active + by) % items.length);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => step(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => step(-1),
      },
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, min(76, size.height * 0.1), 16, 16),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: 580,
              maxHeight: min(520, size.height * 0.8),
            ),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.popShadow,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _head(() {
                    if (items.isNotEmpty) choose(items[active]);
                  }),
                  Divider(height: 1, color: AppColors.border),
                  if (items.isEmpty)
                    const NoResults()
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, item) in items.indexed) ...[
                              if (i == 0 || items[i - 1].group != item.group)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    11,
                                    8,
                                    11,
                                    5,
                                  ),
                                  child: Text(
                                    item.group,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textFaint,
                                    ),
                                  ),
                                ),
                              _row(
                                item,
                                active: i == active,
                                onTap: () => choose(item),
                                onHover: () {
                                  if (i != _active) {
                                    setState(() => _active = i);
                                  }
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _head(VoidCallback onSubmit) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            Icon(Icons.search, size: 19, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _query,
                autofocus: true,
                onChanged: (_) => setState(() => _active = 0),
                onSubmitted: (_) => onSubmit(),
                style: TextStyle(fontSize: 16, color: AppColors.textPrimary),
                decoration:
                    const InputDecoration.collapsed(
                      hintText: 'Search hosts, pages and snippets',
                    ).copyWith(
                      filled: false,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
              ),
            ),
            if (!isPhone(context)) const KeyHint('Esc'),
          ],
        ),
      ),
    );
  }

  Widget _row(
    _Item item, {
    required bool active,
    required VoidCallback onTap,
    required VoidCallback onHover,
  }) {
    return MouseRegion(
      key: active ? _activeKey : null,
      onHover: (_) => onHover(),
      child: InkWell(
        onTap: onTap,
        canRequestFocus: false,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: active ? AppColors.tint : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              IconTile(item.icon, color: item.color, small: true),
              const SizedBox(width: 12),
              Expanded(child: CardText(item.title, item.sub, titleSize: 13.5)),
              if (active) ...[
                const SizedBox(width: 12),
                Text(
                  item.hint,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
