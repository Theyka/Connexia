import 'package:dartssh2/dartssh2.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_providers.dart';
import '../state/key_utils.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../widgets/band_selection.dart';
import '../widgets/card_picking.dart';
import '../widgets/key_details_panel.dart';
import '../widgets/kit.dart';
import '../widgets/multi_select_bar.dart';
import '../widgets/slide_panel.dart';
import '../widgets/text_prompt_dialog.dart';

enum _Panel { none, form, create }

class KeysScreen extends ConsumerStatefulWidget {
  const KeysScreen({super.key});

  @override
  ConsumerState<KeysScreen> createState() => _KeysScreenState();
}

class _KeysScreenState extends ConsumerState<KeysScreen>
    with BandSelection, CardPicking {
  final _search = TextEditingController();
  String _query = '';
  _Panel _panel = _Panel.none;
  String? _editId;

  /// What has to be worked out from the keys, by id and private key: whether
  /// it needs a passphrase, and its fingerprint.
  final Map<String, ({String pem, bool locked, String? fingerprint})> _details =
      {};

  @override
  AppSection get pickSection => AppSection.keys;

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
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _readKeys(List<Identity> identities) async {
    final vault = ref.read(vaultProvider);
    var changed = false;
    for (final identity in identities) {
      final secret = identity.encryptedKeyPem;
      if (_details[identity.id]?.pem == secret) continue;
      // Marked first, so that a rebuild meanwhile does not read it again.
      _details[identity.id] = (pem: secret, locked: false, fingerprint: null);
      var locked = false;
      try {
        locked = SSHKeyPair.isEncryptedPem(await vault.decrypt(secret));
      } catch (_) {}
      _details[identity.id] = (
        pem: secret,
        locked: locked,
        fingerprint: await publicKeyFingerprint(identity.publicKey),
      );
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  void _open(_Panel panel, [String? id]) => setState(() {
    _panel = panel;
    _editId = id;
  });

  void _close() => _open(_Panel.none);

  @override
  Widget build(BuildContext context) {
    ref.listen(keyEditorRequestProvider, (_, next) {
      if (next == null) return;
      ref.read(keyEditorRequestProvider.notifier).state = null;
      _open(_Panel.form, next);
    });
    final loaded = ref.watch(scopedIdentitiesProvider);
    if (loaded.hasError) {
      return EmptyPage(
        icon: Icons.error_outline,
        title: 'Could not load your keys',
        message: '${loaded.error}',
      );
    }
    if (!loaded.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    final identities = loaded.requireValue;
    _readKeys(identities);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final identity in identities)
        if ([
          identity.name,
          identity.comment,
          identity.publicKey,
          _details[identity.id]?.fingerprint ?? '',
        ].any((text) => text.toLowerCase().contains(q)))
          identity,
    ];
    syncPicked([for (final identity in shown) identity.id]);

    final editing = identities.where((i) => i.id == _editId).firstOrNull;
    final createButton = FilledButton.icon(
      onPressed: () => _open(_Panel.create),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('Create key'),
    );

    return PanelHost(
      onClose: _close,
      panel: switch (_panel) {
        _Panel.none => null,
        _Panel.create => KeyGeneratePanel(
          onClose: _close,
          onGenerated: (id) => _open(_Panel.form, id),
        ),
        _Panel.form when _editId != null && editing == null => null,
        _Panel.form => KeyFormPanel(
          key: ValueKey(_editId),
          identity: editing,
          onClose: _close,
          onDelete: editing == null ? null : () => _delete(editing),
        ),
      },
      child: pickArea(
        AppPage(
          controller: pageScroll,
          physics: bandScrollPhysics,
          title: 'Keys',
          sub:
              'Sign in without typing a password. Private keys are always '
              'encrypted.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _open(_Panel.form),
              icon: const Icon(Icons.upload_file, size: 17),
              label: const Text('Add a key'),
            ),
            createButton,
          ],
          search: SearchBox(
            controller: _search,
            hint: 'Search keys',
            onChanged: (value) => setState(() => _query = value),
          ),
          slivers: [
            if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: identities.isEmpty
                    ? EmptyPage(
                        icon: Icons.vpn_key_outlined,
                        title: 'No keys yet',
                        message:
                            'Create a new key, or add one you already '
                            'have.',
                        action: createButton,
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
      ),
    );
  }

  int _usedBy(Identity identity) {
    final groups = ref.watch(scopedGroupsProvider).valueOrNull ?? const [];
    final shared = {
      for (final group in groups)
        if (group.keyId == identity.id) group.id,
    };
    return (ref.watch(scopedHostsProvider).valueOrNull ?? const [])
        .where(
          (host) =>
              host.keyId == identity.id ||
              (host.authType.isEmpty && shared.contains(host.groupId)),
        )
        .length;
  }

  Widget _row(Identity identity) {
    final details = _details[identity.id];
    final used = _usedBy(identity);
    final small = TextStyle(fontSize: 12.5, color: AppColors.textSecondary);
    return LayoutBuilder(
      key: bandCardKey(identity.id),
      builder: (context, constraints) => ListRow(
        selected:
            multiSelected.contains(identity.id) ||
            (multiSelected.isEmpty && _editId == identity.id),
        onTap: () =>
            tapCard(identity.id, () => _open(_Panel.form, identity.id)),
        onMenu: (at) => _menu(identity, at),
        onHover: (hovered) {
          final target = HoveredEditTarget(HoveredEditKind.key, identity.id);
          final notifier = ref.read(hoveredEditTargetProvider.notifier);
          if (hovered) {
            notifier.state = target;
          } else if (notifier.state == target) {
            notifier.state = null;
          }
        },
        child: Row(
          children: [
            const IconTile(Icons.vpn_key_outlined, small: true),
            const SizedBox(width: 13),
            Expanded(
              child: CardText(
                identity.name,
                [
                  keyTypeOf(identity.publicKey),
                  identity.comment,
                ].where((text) => text.isNotEmpty).join(', '),
                titleSize: 13.5,
                trailing: details?.locked ?? false
                    ? Tooltip(
                        message: 'Protected with a passphrase',
                        child: Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: AppColors.textSecondary,
                        ),
                      )
                    : null,
              ),
            ),
            if (constraints.maxWidth >= 700)
              Expanded(
                child: Text(
                  details?.fingerprint ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small.copyWith(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 12,
                  ),
                ),
              ),
            if (constraints.maxWidth >= 500)
              SizedBox(
                width: 130,
                child: Text(
                  used == 0 ? 'Not used' : 'Used by ${plural(used, 'host')}',
                  textAlign: TextAlign.right,
                  style: small,
                ),
              ),
            const SizedBox(width: 6),
            ToolButton(
              icon: Icons.content_copy_outlined,
              tooltip: 'Copy public key',
              onTap: identity.publicKey.isEmpty
                  ? null
                  : () => _copyPublic(identity),
            ),
            MoreButton(onOpen: (at) => _menu(identity, at)),
          ],
        ),
      ),
    );
  }

  Future<void> _copyPublic(Identity identity) =>
      copyText(context, identity.publicKey, 'Public key copied');

  Future<void> _menu(Identity identity, Offset at) async {
    final action = await showContextMenuAt<String>(
      context: context,
      globalPosition: at,
      items: [
        const AppMenuItem(
          value: 'edit',
          icon: Icons.edit_outlined,
          label: 'Edit',
        ),
        if (identity.publicKey.isNotEmpty)
          const AppMenuItem(
            value: 'copy',
            icon: Icons.content_copy_outlined,
            label: 'Copy public key',
          ),
        const AppMenuItem(
          value: 'passphrase',
          icon: Icons.lock_outline,
          label: 'Set passphrase',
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
      case 'edit':
        _open(_Panel.form, identity.id);
      case 'copy':
        await _copyPublic(identity);
      case 'passphrase':
        await _setPassphrase(identity);
      case 'select':
        togglePicked(identity.id);
      case 'delete':
        await _delete(identity);
    }
  }

  Future<void> _setPassphrase(Identity identity) async {
    final passphrase = await showTextPrompt(
      context,
      title: 'Set passphrase',
      label: 'Passphrase',
      confirmLabel: 'Save',
      obscure: true,
    );
    if (passphrase == null || !mounted) return;
    final db = ref.read(appDatabaseProvider);
    final encrypted = await ref.read(vaultProvider).encrypt(passphrase);
    // An upsert would reject the companion for lacking the required columns.
    await (db.update(db.identities)..where((t) => t.id.equals(identity.id)))
        .write(IdentitiesCompanion(encryptedPassphrase: Value(encrypted)));
  }

  Future<void> _delete(Identity identity) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Delete key?',
      message:
          'Delete "${identity.name}"? Hosts that use it will ask for another '
          'way to sign in.',
    );
    if (confirmed) {
      await ref.read(appDatabaseProvider).deleteIdentity(identity.id);
    }
  }

  Future<void> _deletePicked() async {
    final ids = multiSelected.toList();
    if (ids.isEmpty) return;
    final confirmed = await confirmDanger(
      context,
      title: 'Delete keys?',
      message: 'Delete ${plural(ids.length, 'key')}? This cannot be undone.',
    );
    if (!confirmed) return;
    final db = ref.read(appDatabaseProvider);
    for (final id in ids) {
      await db.deleteIdentity(id);
    }
    if (mounted) clearPicked();
  }
}
