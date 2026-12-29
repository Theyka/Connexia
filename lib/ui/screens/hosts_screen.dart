import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/sync/team_providers.dart';
import '../state/connected_hosts.dart';
import '../state/connection_helpers.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../state/ui_prefs.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/host_icons.dart';
import '../widgets/band_selection.dart';
import '../widgets/card_anchor.dart';
import '../widgets/card_picking.dart';
import '../widgets/host_details_panel.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';
import '../widgets/select_field.dart';
import '../widgets/slide_panel.dart';

enum _GroupChoice { groupOnly, withHosts }

/// What the panel at the side shows. Without an [id] it is a form for a new
/// host or group.
class _Editor {
  const _Editor.host(this.id, {this.groupId}) : isGroup = false;
  const _Editor.group(this.id) : isGroup = true, groupId = null;

  final bool isGroup;
  final String? id;
  final String? groupId;
}

class HostsScreen extends ConsumerStatefulWidget {
  const HostsScreen({super.key});

  @override
  ConsumerState<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends ConsumerState<HostsScreen>
    with BandSelection, CardPicking {
  static const _all = 'all';
  static const _favorites = 'favorites';

  /// How many groups a phone shows above the hosts. The rest is in a sheet.
  static const _phoneGroups = 4;

  final _search = TextEditingController();
  String _query = '';

  /// [_all], [_favorites] or the id of a protocol.
  String _filter = _all;
  String? _openGroupId;
  _Editor? _editor;

  List<Host> _hosts = const [];
  List<Group> _groups = const [];

  static String _hostKey(String id) => 'h:$id';
  static String _groupKey(String id) => 'g:$id';

  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  AppSection get pickSection => AppSection.hosts;

  @override
  List<MultiSelectAction> pickActions() => [
    MultiSelectAction(
      icon: Icons.terminal,
      label: 'Connect',
      onTap: _pickedHosts.isEmpty ? null : _connectPicked,
    ),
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
      if (!mounted) return;
      _onHostRequest(ref.read(hostEditorRequestProvider));
      _onGroupRequest(ref.read(groupEditorRequestProvider));
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _onHostRequest(HostEditorRequest? request) {
    if (request == null) return;
    ref.read(hostEditorRequestProvider.notifier).state = null;
    setState(
      () => _editor = _Editor.host(request.hostId, groupId: request.groupId),
    );
  }

  void _onGroupRequest(GroupEditorRequest? request) {
    if (request == null) return;
    ref.read(groupEditorRequestProvider.notifier).state = null;
    setState(() => _editor = _Editor.group(request.groupId));
  }

  void _closeEditor() => setState(() => _editor = null);

  void _openGroup(String? id) {
    setState(() {
      // A group opens with everything in it, not only what was searched for.
      if (id != null) {
        _search.clear();
        _query = '';
      }
      _openGroupId = id;
      multiSelected.clear();
    });
    if (pageScroll.hasClients) pageScroll.jumpTo(0);
  }

  bool _matches(Host host) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty ||
        [
          host.name,
          host.address,
          host.username,
          host.tags,
          host.notes,
          host.protocol,
        ].any((text) => text.toLowerCase().contains(q));
  }

  List<Host> _sorted(Iterable<Host> hosts, HostSort sort) {
    int byName(Host a, Host b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    int byUse(Host a, Host b) {
      final order = (b.lastConnected ?? never).compareTo(
        a.lastConnected ?? never,
      );
      return order == 0 ? byName(a, b) : order;
    }

    return hosts.toList()..sort(sort == HostSort.name ? byName : byUse);
  }

  /// The groups that get a card when there is no room for all [groups].
  List<Group> _firstGroups(List<Group> groups, HostSort sort) {
    final sorted = _byName(groups);
    if (sort == HostSort.lastUsed) {
      final used = <String, DateTime>{};
      for (final Host(:groupId, :lastConnected) in _hosts) {
        if (groupId == null || lastConnected == null) continue;
        final last = used[groupId];
        if (last == null || lastConnected.isAfter(last)) {
          used[groupId] = lastConnected;
        }
      }
      final never = DateTime.fromMillisecondsSinceEpoch(0);
      mergeSort(
        sorted,
        compare: (a, b) => (used[b.id] ?? never).compareTo(used[a.id] ?? never),
      );
    }
    return sorted.take(_phoneGroups).toList();
  }

  static List<Group> _byName(List<Group> groups) =>
      groups.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Future<void> _pickGroup(List<Group> groups) async {
    final sizes = <String, int>{};
    for (final Host(:groupId) in _hosts) {
      if (groupId != null) sizes[groupId] = (sizes[groupId] ?? 0) + 1;
    }
    final picked = await showSelectSheet(
      context: context,
      autofocus: false,
      options: [
        for (final group in _byName(groups))
          SelectOption(
            group.id,
            group.name,
            subtitle: plural(sizes[group.id] ?? 0, 'host'),
            icon: Icons.folder_outlined,
            iconColor: _groupColor(group),
          ),
      ],
    );
    if (picked != null && mounted) _openGroup(picked.value);
  }

  static Color _groupColor(Group group) =>
      group.color == null ? AppColors.folder : Color(group.color!);

  @override
  Widget build(BuildContext context) {
    ref.listen(hostEditorRequestProvider, (_, next) => _onHostRequest(next));
    ref.listen(groupEditorRequestProvider, (_, next) => _onGroupRequest(next));

    final hosts = ref.watch(scopedHostsProvider);
    final groups = ref.watch(scopedGroupsProvider);
    final identities = ref.watch(scopedIdentitiesProvider);
    final error = hosts.error ?? groups.error ?? identities.error;
    if (error != null) {
      return EmptyPage(
        icon: Icons.error_outline,
        title: 'Could not load your hosts',
        message: '$error',
      );
    }
    if (!hosts.hasValue || !groups.hasValue || !identities.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    _hosts = hosts.requireValue;
    _groups = groups.requireValue;

    final page = _page(context);
    final panel = _panel(identities.requireValue);
    anchorCards(
      panelOpen: panel != null,
      edited: switch (_editor) {
        _Editor(:final id?, :final isGroup) =>
          isGroup ? _groupKey(id) : _hostKey(id),
        _ => null,
      },
    );
    return PanelHost(
      onClose: _closeEditor,
      panel: panel,
      child: pickArea(page),
    );
  }

  Widget? _panel(List<Identity> identities) {
    final editor = _editor;
    if (editor == null) return null;
    final key = ValueKey((editor.isGroup, editor.id, editor.groupId));
    if (editor.isGroup) {
      final group = _groups.where((g) => g.id == editor.id).firstOrNull;
      if (editor.id != null && group == null) return null;
      return GroupPanel(
        key: key,
        group: group,
        hosts: _hosts,
        identities: identities,
        onClose: _closeEditor,
        onDelete: () => _deleteGroup(group!),
      );
    }
    final host = _hosts.where((h) => h.id == editor.id).firstOrNull;
    if (editor.id != null && host == null) return null;
    return HostPanel(
      key: key,
      host: host,
      groups: _groups,
      identities: identities,
      initialGroupId: editor.groupId,
      onClose: _closeEditor,
      onDelete: () => _deleteHost(host!),
    );
  }

  Widget _page(BuildContext context) {
    final prefs = ref.watch(uiPrefsProvider);
    final connected = ref.watch(connectedHostIdsProvider);
    final openGroup = _groups.where((g) => g.id == _openGroupId).firstOrNull;
    final here = openGroup == null
        ? _hosts
        : _hosts.where((h) => h.groupId == openGroup.id).toList();

    final protocols = {for (final host in _hosts) host.protocol};
    final filters = [
      (_all, 'All'),
      (_favorites, 'Favorites'),
      if (protocols.length > 1)
        for (final protocol in HostProtocol.values)
          if (protocols.contains(protocol.id))
            (protocol.id, protocolName(protocol)),
    ];
    if (!filters.any((filter) => filter.$1 == _filter)) _filter = _all;

    final searching = _query.trim().isNotEmpty;
    final list = _sorted(
      here.where(
        (host) =>
            _matches(host) &&
            (_filter == _all ||
                (_filter == _favorites
                    ? host.favorite
                    : host.protocol == _filter)),
      ),
      prefs.hostSort,
    );
    // A search shows the groups with that name and those of the found hosts.
    final found = {
      if (searching)
        for (final host in list) host.groupId,
    };
    final shownGroups = openGroup != null || _filter != _all
        ? const <Group>[]
        : [
            for (final group in _groups)
              if (found.contains(group.id) ||
                  group.name.toLowerCase().contains(
                    _query.trim().toLowerCase(),
                  ))
                group,
          ];
    syncPicked([
      for (final group in shownGroups) _groupKey(group.id),
      for (final host in list) _hostKey(host.id),
    ]);

    final phone = isPhone(context);
    final moreGroups = phone && shownGroups.length > _phoneGroups;
    final groupCards = moreGroups
        ? _firstGroups(shownGroups, prefs.hostSort)
        : shownGroups;

    const groupGrid = CardGridDelegate(minWidth: 210, height: 70);
    const hostGrid = CardGridDelegate(minWidth: 258, height: 112);
    final side = AppPage.padding(context);
    final Widget? message;
    if (_hosts.isEmpty && _groups.isEmpty) {
      message = EmptyPage(
        icon: Icons.dns_outlined,
        title: 'No hosts yet',
        message:
            'A host is a server you connect to. You only need its address to '
            'start.',
        action: FilledButton.icon(
          onPressed: () => showHostEditor(ref),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add your first host'),
        ),
      );
    } else if (list.isNotEmpty || shownGroups.isNotEmpty) {
      message = null;
    } else if (searching) {
      message = const NoResults();
    } else if (_filter == _favorites) {
      message = const NoResults(
        'No favorites yet. Click the star on a host to add it.',
      );
    } else if (openGroup != null && here.isEmpty) {
      message = EmptyPage(
        icon: Icons.folder_open_outlined,
        title: 'This group is empty',
        message: 'New hosts you add here can use the sign-in of the group.',
        action: FilledButton.icon(
          onPressed: () => showHostEditor(ref, groupId: openGroup.id),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New host in this group'),
        ),
      );
    } else {
      message = const NoResults('No hosts of this kind here');
    }

    return AppPage(
      controller: pageScroll,
      anchor: cardAnchor,
      physics: bandScrollPhysics,
      title: openGroup?.name ?? 'Hosts',
      subWidget: openGroup == null
          ? null
          : _GroupCrumb(count: here.length, onBack: () => _openGroup(null)),
      sub:
          '${plural(_hosts.length, 'host')}'
          '${_groups.isEmpty ? '' : ' in ${plural(_groups.length, 'group')}'}',
      actions: [
        if (openGroup == null)
          OutlinedButton.icon(
            onPressed: () => showGroupEditor(ref),
            icon: const Icon(Icons.create_new_folder_outlined, size: 17),
            label: const Text('New group'),
          )
        else ...[
          if (here.isNotEmpty)
            OutlinedButton(
              onPressed: () => _connect(here),
              child: const Text('Connect to all'),
            ),
          ToolButton(
            icon: Icons.edit_outlined,
            tooltip: 'Edit group',
            size: 36,
            onTap: () => showGroupEditor(ref, group: openGroup),
          ),
        ],
        FilledButton.icon(
          onPressed: () => showHostEditor(ref, groupId: openGroup?.id),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New host'),
        ),
      ],
      search: SearchBox(
        controller: _search,
        hint: 'Search hosts, addresses, tags',
        onChanged: (value) => setState(() => _query = value),
      ),
      filters: FilterChips(
        options: filters,
        value: _filter,
        onChanged: (value) => setState(() => _filter = value),
      ),
      slivers: [
        if (message != null)
          SliverFillRemaining(hasScrollBody: false, child: message),
        if (shownGroups.isNotEmpty) ...[
          SliverPadding(
            padding: side,
            sliver: SliverToBoxAdapter(
              child: SectionHeading(
                'Groups',
                count: shownGroups.length,
                first: true,
                trailing: moreGroups
                    ? TextButton(
                        style: smallButtonStyle(),
                        onPressed: () => _pickGroup(shownGroups),
                        child: const Text('Show all'),
                      )
                    : null,
              ),
            ),
          ),
          if (phone)
            SliverPadding(
              padding: side,
              sliver: SliverGrid.builder(
                gridDelegate: const CardGridDelegate(
                  minWidth: 150,
                  height: 60,
                  gap: 10,
                ),
                itemCount: groupCards.length,
                itemBuilder: (context, index) =>
                    _groupCard(groupCards[index], connected, small: true),
              ),
            )
          else
            SliverPadding(
              padding: side,
              sliver: AnchoredCards(
                anchor: cardAnchor,
                indexOf: (card) =>
                    shownGroups.indexWhere((g) => _groupKey(g.id) == card),
                grid: groupGrid,
                sliver: SliverGrid.builder(
                  gridDelegate: groupGrid,
                  itemCount: shownGroups.length,
                  itemBuilder: (context, index) =>
                      _groupCard(shownGroups[index], connected),
                ),
              ),
            ),
        ],
        if (list.isNotEmpty) ...[
          SliverPadding(
            padding: side,
            sliver: SliverToBoxAdapter(
              child: SectionHeading(
                switch (_filter) {
                  _all => 'Hosts',
                  final filter =>
                    filters.firstWhere((option) => option.$1 == filter).$2,
                },
                count: list.length,
                first: shownGroups.isEmpty,
                trailing: _ViewOptions(prefs: prefs),
              ),
            ),
          ),
          SliverPadding(
            padding: side,
            sliver: AnchoredCards(
              anchor: cardAnchor,
              indexOf: (card) =>
                  list.indexWhere((host) => _hostKey(host.id) == card),
              grid: prefs.hostList ? null : hostGrid,
              sliver: prefs.hostList
                  ? SliverListBox(
                      itemCount: list.length,
                      itemBuilder: (context, index) =>
                          _hostRow(list[index], connected),
                    )
                  : SliverGrid.builder(
                      gridDelegate: hostGrid,
                      itemCount: list.length,
                      itemBuilder: (context, index) =>
                          _hostCard(list[index], connected),
                    ),
            ),
          ),
        ],
      ],
    );
  }

  bool _isSelected(String key, {required bool isGroup, required String id}) =>
      multiSelected.contains(key) ||
      (multiSelected.isEmpty &&
          _editor?.id == id &&
          _editor?.isGroup == isGroup);

  void _hovered(HoveredEditKind kind, String id, bool hovered) {
    final target = HoveredEditTarget(kind, id);
    final notifier = ref.read(hoveredEditTargetProvider.notifier);
    if (hovered) {
      notifier.state = target;
    } else if (notifier.state == target) {
      notifier.state = null;
    }
  }

  Widget _groupCard(Group group, Set<String> connected, {bool small = false}) {
    final key = _groupKey(group.id);
    final inside = _hosts.where((host) => host.groupId == group.id);
    final on = inside.where((host) => connected.contains(host.id)).length;
    return HoverCard(
      key: bandCardKey(key),
      selected: _isSelected(key, isGroup: true, id: group.id),
      padding: small
          ? const EdgeInsets.symmetric(horizontal: 11, vertical: 8)
          : const EdgeInsets.fromLTRB(13, 12, 9, 12),
      onTap: () => tapCard(key, () => _openGroup(group.id)),
      onMenu: (at) => _groupMenu(group, at),
      onHover: (value) => _hovered(HoveredEditKind.group, group.id, value),
      builder: (context, _) => Row(
        children: [
          IconTile(
            Icons.folder_outlined,
            color: _groupColor(group),
            small: small,
          ),
          SizedBox(width: small ? 10 : 12),
          Expanded(
            child: CardText(
              group.name,
              on > 0
                  ? '$on of ${inside.length} connected'
                  : plural(inside.length, 'host'),
            ),
          ),
          // A small card has the menu on a long press.
          if (!small) MoreButton(onOpen: (at) => _groupMenu(group, at)),
        ],
      ),
    );
  }

  Widget _hostCard(Host host, Set<String> connected) {
    final key = _hostKey(host.id);
    return HoverCard(
      key: bandCardKey(key),
      selected: _isSelected(key, isGroup: false, id: host.id),
      onTap: () => tapCard(key, () => connectSavedHost(context, ref, host)),
      onMenu: (at) => _hostMenu(host, at),
      onHover: (value) => _hovered(HoveredEditKind.host, host.id, value),
      builder: (context, hovered) => Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 26),
                  child: Row(
                    children: [
                      IconTile(hostIcon(host), color: hostColor(host, _groups)),
                      const SizedBox(width: 12),
                      Expanded(child: CardText(host.name, hostLogin(host))),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 32,
                  child: _hostFoot(host, connected, hovered),
                ),
              ],
            ),
          ),
          Positioned(
            top: 9,
            right: 8,
            child: ToolButton(
              icon: host.favorite ? Icons.star : Icons.star_outline,
              tooltip: host.favorite
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              color: host.favorite ? AppColors.star : AppColors.textFaint,
              onTap: () => _toggleFavorite(host),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hostFoot(Host host, Set<String> connected, bool hovered) {
    final tags = host.tags
        .split(',')
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .join(', ');
    final hasMouse = isDesktop;
    return Row(
      children: [
        _protocolPill(host),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tags,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        if (!hovered) _hostState(host, connected),
        if (hovered)
          ToolButton(
            icon: Icons.edit_outlined,
            tooltip: 'Edit',
            onTap: () => showHostEditor(ref, host: host),
          ),
        if (hovered || !hasMouse)
          Transform.translate(
            offset: const Offset(6, 0),
            child: MoreButton(onOpen: (at) => _hostMenu(host, at)),
          ),
      ],
    );
  }

  Widget _protocolPill(Host host) {
    final protocol = HostProtocol.fromId(host.protocol);
    return Pill(
      protocolName(protocol),
      kind: protocol == HostProtocol.telnet ? PillKind.warn : PillKind.plain,
    );
  }

  Widget _hostState(Host host, Set<String> connected) {
    if (connected.contains(host.id)) {
      return const Pill('Connected', kind: PillKind.ok);
    }
    return Text(
      host.lastConnected == null ? 'Never used' : timeAgo(host.lastConnected!),
      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
    );
  }

  Widget _hostRow(Host host, Set<String> connected) {
    final key = _hostKey(host.id);
    final group = _groups.where((g) => g.id == host.groupId).firstOrNull;
    return LayoutBuilder(
      key: bandCardKey(key),
      builder: (context, constraints) => ListRow(
        selected: _isSelected(key, isGroup: false, id: host.id),
        onTap: () => tapCard(key, () => connectSavedHost(context, ref, host)),
        onMenu: (at) => _hostMenu(host, at),
        onHover: (value) => _hovered(HoveredEditKind.host, host.id, value),
        child: Row(
          children: [
            IconTile(
              hostIcon(host),
              color: hostColor(host, _groups),
              small: true,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: CardText(
                host.name,
                hostLogin(host),
                titleSize: 13.5,
                trailing: host.favorite
                    ? const Icon(Icons.star, size: 14, color: AppColors.star)
                    : null,
              ),
            ),
            if (constraints.maxWidth >= 700)
              SizedBox(
                width: 150,
                child: Text(
                  group?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            if (constraints.maxWidth >= 500)
              SizedBox(
                width: 78,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _protocolPill(host),
                ),
              ),
            SizedBox(
              width: 100,
              child: Align(
                alignment: Alignment.centerRight,
                child: _hostState(host, connected),
              ),
            ),
            const SizedBox(width: 6),
            MoreButton(onOpen: (at) => _hostMenu(host, at)),
          ],
        ),
      ),
    );
  }

  List<Host> get _pickedHosts => [
    for (final host in _hosts)
      if (multiSelected.contains(_hostKey(host.id)) ||
          (host.groupId != null &&
              multiSelected.contains(_groupKey(host.groupId!))))
        host,
  ];

  void _connect(List<Host> hosts) {
    clearPicked();
    for (final host in hosts) {
      connectSavedHost(context, ref, host);
    }
  }

  void _connectPicked() => _connect(_pickedHosts);

  Future<void> _toggleFavorite(Host host) =>
      _db.upsertHost(host.copyWith(favorite: !host.favorite).toCompanion(true));

  List<PopupMenuEntry<String>> get _pickedMenu => [
    if (_pickedHosts.isNotEmpty)
      const AppMenuItem(
        value: 'connectPicked',
        icon: Icons.terminal,
        label: 'Connect to selected',
      ),
    const AppMenuItem(
      value: 'clear',
      icon: Icons.close,
      label: 'Clear selection',
    ),
    const PopupMenuDivider(),
    const AppMenuItem(
      value: 'deletePicked',
      icon: Icons.delete_outline,
      label: 'Delete selected',
      danger: true,
    ),
  ];

  void _onPickedAction(String? action) {
    switch (action) {
      case 'connectPicked':
        _connectPicked();
      case 'clear':
        clearPicked();
      case 'deletePicked':
        _deletePicked();
    }
  }

  Future<void> _hostMenu(Host host, Offset at) async {
    final key = _hostKey(host.id);
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: multiSelected.contains(key)
          ? _pickedMenu
          : [
              const AppMenuItem(
                value: 'connect',
                icon: Icons.terminal,
                label: 'Connect',
              ),
              const AppMenuItem(
                value: 'edit',
                icon: Icons.edit_outlined,
                label: 'Edit',
              ),
              const AppMenuItem(
                value: 'duplicate',
                icon: Icons.content_copy_outlined,
                label: 'Duplicate',
              ),
              AppMenuItem(
                value: 'favorite',
                icon: host.favorite ? Icons.star_outline : Icons.star,
                label: host.favorite
                    ? 'Remove from favorites'
                    : 'Add to favorites',
              ),
              CardPicking.selectMenuItem,
              const PopupMenuDivider(),
              const AppMenuItem(
                value: 'delete',
                icon: Icons.delete_outline,
                label: 'Delete',
                danger: true,
              ),
            ],
    );
    if (!mounted) return;
    switch (action) {
      case 'connect':
        await connectSavedHost(context, ref, host);
      case 'edit':
        showHostEditor(ref, host: host);
      case 'duplicate':
        await _db.duplicateHost(host);
      case 'favorite':
        await _toggleFavorite(host);
      case 'select':
        togglePicked(key);
      case 'delete':
        await _deleteHost(host);
      default:
        _onPickedAction(action);
    }
  }

  Future<void> _groupMenu(Group group, Offset at) async {
    final key = _groupKey(group.id);
    final inside = _hosts.where((host) => host.groupId == group.id).toList();
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: multiSelected.contains(key)
          ? _pickedMenu
          : [
              const AppMenuItem(
                value: 'open',
                icon: Icons.folder_open_outlined,
                label: 'Open',
              ),
              if (inside.isNotEmpty)
                const AppMenuItem(
                  value: 'connect',
                  icon: Icons.terminal,
                  label: 'Connect to all hosts',
                ),
              const AppMenuItem(
                value: 'add',
                icon: Icons.add,
                label: 'New host in this group',
              ),
              const AppMenuItem(
                value: 'edit',
                icon: Icons.edit_outlined,
                label: 'Edit',
              ),
              const AppMenuItem(
                value: 'duplicate',
                icon: Icons.content_copy_outlined,
                label: 'Duplicate',
              ),
              CardPicking.selectMenuItem,
              const PopupMenuDivider(),
              const AppMenuItem(
                value: 'delete',
                icon: Icons.delete_outline,
                label: 'Delete',
                danger: true,
              ),
            ],
    );
    if (!mounted) return;
    switch (action) {
      case 'open':
        _openGroup(group.id);
      case 'connect':
        _connect(inside);
      case 'add':
        showHostEditor(ref, groupId: group.id);
      case 'edit':
        showGroupEditor(ref, group: group);
      case 'duplicate':
        await _duplicateGroup(group, inside.length);
      case 'select':
        togglePicked(key);
      case 'delete':
        await _deleteGroup(group);
      default:
        _onPickedAction(action);
    }
  }

  /// Asks what to do with the hosts of a group.
  Future<_GroupChoice?> _askAboutHosts({
    required String title,
    required String message,
    required String withHosts,
    required String groupOnly,
    bool danger = false,
  }) => showDialog<_GroupChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: danger ? dangerButtonStyle() : null,
          onPressed: () => Navigator.of(context).pop(_GroupChoice.withHosts),
          child: Text(withHosts),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_GroupChoice.groupOnly),
          child: Text(groupOnly),
        ),
      ],
    ),
  );

  Future<void> _duplicateGroup(Group group, int hostCount) async {
    final choice = hostCount == 0
        ? _GroupChoice.groupOnly
        : await _askAboutHosts(
            title: 'Duplicate group?',
            message:
                'Also copy the ${plural(hostCount, 'host')} in '
                '"${group.name}"? Saved passwords are copied too.',
            withHosts: 'Group and hosts',
            groupOnly: 'Only the group',
          );
    if (choice == null) return;
    await _db.duplicateGroup(
      group,
      withHosts: choice == _GroupChoice.withHosts,
    );
  }

  Future<void> _deleteGroup(Group group) async {
    final inside = _hosts.where((host) => host.groupId == group.id).length;
    if (inside == 0) {
      final confirmed = await confirmDanger(
        context,
        title: 'Delete group?',
        message: 'Delete "${group.name}"? It has no hosts in it.',
      );
      if (confirmed) await _db.deleteGroup(group.id);
      return;
    }
    final choice = await _askAboutHosts(
      title: 'Delete group?',
      message:
          '"${group.name}" has ${plural(inside, 'host')} in it. What should '
          'happen to ${inside == 1 ? 'it' : 'them'}?',
      withHosts: 'Delete the hosts too',
      groupOnly: 'Keep the hosts',
      danger: true,
    );
    if (choice == null) return;
    if (choice == _GroupChoice.withHosts) {
      await _db.deleteHostsInGroup(group.id);
    }
    await _db.deleteGroup(group.id);
  }

  Future<void> _deleteHost(Host host) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Delete host?',
      message: 'Delete "${host.name}"? This cannot be undone.',
    );
    if (confirmed) await _db.deleteHost(host.id);
  }

  Future<void> _deletePicked() async {
    final hosts = [
      for (final host in _hosts)
        if (multiSelected.contains(_hostKey(host.id))) host.id,
    ];
    final groups = [
      for (final group in _groups)
        if (multiSelected.contains(_groupKey(group.id))) group.id,
    ];
    if (hosts.isEmpty && groups.isEmpty) return;
    final what = [
      if (groups.isNotEmpty) plural(groups.length, 'group'),
      if (hosts.isNotEmpty) plural(hosts.length, 'host'),
    ].join(' and ');
    final confirmed = await confirmDanger(
      context,
      title: 'Delete selected?',
      message:
          'Delete $what? '
          '${groups.isEmpty ? '' : 'Other hosts in the groups stay, without a '
                    'group. '}'
          'This cannot be undone.',
    );
    if (!confirmed) return;
    for (final id in hosts) {
      await _db.deleteHost(id);
    }
    for (final id in groups) {
      await _db.deleteGroup(id);
    }
    if (mounted) clearPicked();
  }
}

/// "All hosts · 3 hosts" below the name of an opened group.
class _GroupCrumb extends StatelessWidget {
  const _GroupCrumb({required this.count, required this.onBack});

  final int count;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onBack,
          borderRadius: BorderRadius.circular(6),
          child: Row(
            children: [
              Icon(Icons.arrow_back, size: 15, color: AppColors.accent),
              const SizedBox(width: 5),
              Text(
                'All hosts',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: mediumWeight,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
        Text(
          ' · ${plural(count, 'host')}',
          style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// The order of the hosts, and cards or a list.
class _ViewOptions extends StatelessWidget {
  const _ViewOptions({required this.prefs});

  final UiPrefs prefs;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MenuButton(
          tooltip: 'Sort hosts',
          options: [for (final sort in HostSort.values) (sort, sort.label)],
          value: prefs.hostSort,
          onChanged: prefs.setHostSort,
        ),
        const SizedBox(width: 8),
        ToolButton(
          icon: Icons.grid_view_outlined,
          tooltip: 'Show as cards',
          selected: !prefs.hostList,
          onTap: () => prefs.setHostList(false),
        ),
        const SizedBox(width: 4),
        ToolButton(
          icon: Icons.list,
          tooltip: 'Show as a list',
          selected: prefs.hostList,
          onTap: () => prefs.setHostList(true),
        ),
      ],
    );
  }
}
