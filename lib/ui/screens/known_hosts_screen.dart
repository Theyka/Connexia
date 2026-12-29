import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/formats.dart';
import '../widgets/band_selection.dart';
import '../widgets/card_picking.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';

class KnownHostsScreen extends ConsumerStatefulWidget {
  const KnownHostsScreen({super.key});

  @override
  ConsumerState<KnownHostsScreen> createState() => _KnownHostsScreenState();
}

class _KnownHostsScreenState extends ConsumerState<KnownHostsScreen>
    with BandSelection, CardPicking {
  final _search = TextEditingController();
  String _query = '';

  @override
  AppSection get pickSection => AppSection.knownHosts;

  @override
  List<MultiSelectAction> pickActions() => [
    MultiSelectAction(
      icon: Icons.delete_outline,
      label: 'Remove',
      danger: true,
      onTap: _removePicked,
    ),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(knownHostsProvider);
    if (loaded.hasError) {
      return EmptyPage(
        icon: Icons.error_outline,
        title: 'Could not load the known hosts',
        message: '${loaded.error}',
      );
    }
    if (!loaded.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    final hosts = loaded.requireValue;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final host in hosts)
        if ([
          host.hostKey,
          host.keyType,
          host.fingerprint,
        ].any((text) => text.toLowerCase().contains(q)))
          host,
    ];
    syncPicked([for (final host in shown) host.hostKey]);

    return pickArea(
      AppPage(
        controller: pageScroll,
        physics: bandScrollPhysics,
        title: 'Known hosts',
        sub:
            'Servers you trusted. Connexia warns you if one of them suddenly '
            'looks different.',
        search: SearchBox(
          controller: _search,
          hint: 'Search known hosts',
          onChanged: (value) => setState(() => _query = value),
        ),
        slivers: [
          if (shown.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: hosts.isEmpty
                  ? const EmptyPage(
                      icon: Icons.shield_outlined,
                      title: 'No known hosts yet',
                      message:
                          'The first time you connect to a server, Connexia '
                          'asks if you trust it. Servers you accept are '
                          'listed here.',
                    )
                  : const NoResults(),
            )
          else
            SliverPadding(
              padding: AppPage.padding(context),
              sliver: SliverListBox(
                itemCount: shown.length,
                itemBuilder: (context, index) => _row(shown[index]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(KnownHost host) {
    return LayoutBuilder(
      key: bandCardKey(host.hostKey),
      builder: (context, constraints) => ListRow(
        selected: multiSelected.contains(host.hostKey),
        onTap: () => tapCard(host.hostKey, () => _copy(host)),
        onMenu: (at) => _menu(host, at),
        child: Row(
          children: [
            const IconTile(Icons.shield_outlined, small: true),
            const SizedBox(width: 13),
            Expanded(
              child: Tooltip(
                message:
                    '${host.fingerprint}\n'
                    'First seen ${formatMinute(host.firstSeen)}\n'
                    'Last seen ${formatMinute(host.lastSeen)}',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: CardText(
                    host.hostKey,
                    host.fingerprint,
                    titleSize: 13.5,
                    mono: true,
                  ),
                ),
              ),
            ),
            if (constraints.maxWidth >= 500) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: 165,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Pill(host.keyType),
                ),
              ),
            ],
            if (constraints.maxWidth >= 700)
              SizedBox(
                width: 130,
                child: Text(
                  'Seen ${timeAgo(host.lastSeen).toLowerCase()}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            ToolButton(
              icon: Icons.content_copy_outlined,
              tooltip: 'Copy fingerprint',
              onTap: () => _copy(host),
            ),
            MoreButton(onOpen: (at) => _menu(host, at)),
          ],
        ),
      ),
    );
  }

  Future<void> _copy(KnownHost host) =>
      copyText(context, host.fingerprint, 'Fingerprint copied');

  Future<void> _menu(KnownHost host, Offset at) async {
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: const [
        AppMenuItem(
          value: 'copy',
          icon: Icons.content_copy_outlined,
          label: 'Copy fingerprint',
        ),
        CardPicking.selectMenuItem,
        PopupMenuDivider(),
        AppMenuItem(
          value: 'remove',
          icon: Icons.delete_outline,
          label: 'Remove',
          danger: true,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'copy':
        await _copy(host);
      case 'select':
        togglePicked(host.hostKey);
      case 'remove':
        final confirmed = await confirmDanger(
          context,
          title: 'Remove known host?',
          message:
              'The next time you connect to "${host.hostKey}" you will be '
              'asked if you trust it.',
          action: 'Remove',
        );
        if (confirmed) {
          await ref.read(appDatabaseProvider).deleteKnownHost(host.hostKey);
        }
    }
  }

  Future<void> _removePicked() async {
    final keys = multiSelected.toList();
    if (keys.isEmpty) return;
    final confirmed = await confirmDanger(
      context,
      title: 'Remove known hosts?',
      message:
          'Remove ${plural(keys.length, 'known host')}? You will be asked if '
          'you trust them the next time you connect.',
      action: 'Remove',
    );
    if (!confirmed) return;
    final db = ref.read(appDatabaseProvider);
    for (final key in keys) {
      await db.deleteKnownHost(key);
    }
    if (mounted) clearPicked();
  }
}
