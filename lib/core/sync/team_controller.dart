import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/state/providers.dart';
import '../crypto/vault.dart';
import '../db/database.dart';
import 'snapshot.dart';
import 'sync_api.dart';
import 'sync_controller.dart';
import 'sync_crypto.dart';
import 'team_crypto.dart';
import 'workspace_secrets.dart';

class TeamState {
  final bool signedIn;

  final bool hasKey;

  final List<WorkspaceSummary> workspaces;

  final String? activeWorkspaceId;

  final Map<String, TeamSyncMeta> syncMeta;

  final bool busy;

  final bool syncing;

  final String? error;

  const TeamState({
    this.signedIn = false,
    this.hasKey = false,
    this.workspaces = const [],
    this.activeWorkspaceId,
    this.syncMeta = const {},
    this.busy = false,
    this.syncing = false,
    this.error,
  });

  TeamState copyWith({
    bool? signedIn,
    bool? hasKey,
    List<WorkspaceSummary>? workspaces,
    String? activeWorkspaceId,
    bool clearActive = false,
    Map<String, TeamSyncMeta>? syncMeta,
    bool? busy,
    bool? syncing,
    String? error,
    bool clearError = false,
  }) {
    return TeamState(
      signedIn: signedIn ?? this.signedIn,
      hasKey: hasKey ?? this.hasKey,
      workspaces: workspaces ?? this.workspaces,
      activeWorkspaceId: clearActive
          ? null
          : (activeWorkspaceId ?? this.activeWorkspaceId),
      syncMeta: syncMeta ?? this.syncMeta,
      busy: busy ?? this.busy,
      syncing: syncing ?? this.syncing,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class TeamSyncMeta {
  final int revision;
  final String lastPushedHash;
  final bool dirty;
  final DateTime? lastSyncedAt;

  final Set<String> hostIds;
  final Set<String> groupIds;
  final Set<String> identityIds;
  final Set<String> snippetIds;

  const TeamSyncMeta({
    this.revision = 0,
    this.lastPushedHash = '',
    this.dirty = false,
    this.lastSyncedAt,
    this.hostIds = const {},
    this.groupIds = const {},
    this.identityIds = const {},
    this.snippetIds = const {},
  });

  TeamSyncMeta copyWith({
    int? revision,
    String? lastPushedHash,
    bool? dirty,
    DateTime? lastSyncedAt,
    Set<String>? hostIds,
    Set<String>? groupIds,
    Set<String>? identityIds,
    Set<String>? snippetIds,
  }) {
    return TeamSyncMeta(
      revision: revision ?? this.revision,
      lastPushedHash: lastPushedHash ?? this.lastPushedHash,
      dirty: dirty ?? this.dirty,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      hostIds: hostIds ?? this.hostIds,
      groupIds: groupIds ?? this.groupIds,
      identityIds: identityIds ?? this.identityIds,
      snippetIds: snippetIds ?? this.snippetIds,
    );
  }
}

class TeamController extends Notifier<TeamState> {
  AppDatabase get _db => ref.read(appDatabaseProvider);
  Vault get _vault => ref.read(vaultProvider);

  /// Marks baselines that were written on this device, by a version that keeps
  /// them out of the personal sync.
  static const _baseFormat = '2';

  /// Marks shared snapshots. Versions before it existed can't decode a marked
  /// one and give up before they push, which is intended: they would replace
  /// the saved passwords with ones only their own user can read, and could
  /// delete rows they merely don't have.
  static const _sharedFormat = 2;
  static final _sharedMarker = RegExp(r'^cx(\d+):');

  /// How long to wait for further edits before sharing them.
  @visibleForTesting
  static Duration pushDelay = const Duration(seconds: 3);

  /// How often to look for changes other members made.
  @visibleForTesting
  static Duration pollInterval = SyncController.syncPollInterval;

  Timer? _pollTimer;
  final Map<String, Timer> _pushTimers = {};

  static const _privateKeyCacheKey = 'connexia_team_private_key';

  /// Id of the account this state belongs to, `null` while signed out.
  String? _userId;

  SimpleKeyPair? _keyPair;
  String? _publicKeyB64;
  Future<void>? _keypairLoading;

  final Map<String, SecretKey> _workspaceKeys = {};

  final Map<String, Future<void>> _syncQueues = {};

  DateTime _suppressDirtyUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  TeamState build() {
    ref.listen(syncControllerProvider, (_, next) => _onAuthChanged(next));
    // The listener only sees later changes, but the user usually is signed in
    // long before the first widget asks for this provider. Deferred because the
    // state cannot be changed while it is being built.
    var disposed = false;
    ref.onDispose(() {
      disposed = true;
      _userId = null;
      _stopAutoSync();
    });
    Future.microtask(() {
      if (!disposed) _onAuthChanged(ref.read(syncControllerProvider));
    });

    ref.listen(hostsProvider, (_, _) => _onPossibleWorkspaceChange());
    ref.listen(groupsProvider, (_, _) => _onPossibleWorkspaceChange());
    ref.listen(identitiesProvider, (_, _) => _onPossibleWorkspaceChange());
    ref.listen(snippetsProvider, (_, _) => _onPossibleWorkspaceChange());
    ref.listen(watchTunnelsProvider, (_, _) => _onPossibleWorkspaceChange());
    return const TeamState();
  }

  void _onPossibleWorkspaceChange() {
    final ws = state.activeWorkspaceId;
    if (ws == null || ws.isEmpty) return;
    if (DateTime.now().isBefore(_suppressDirtyUntil)) return;
    markDirty(ws);
    if (_userId == null) return;
    _pushTimers.remove(ws)?.cancel();
    _pushTimers[ws] = Timer(pushDelay, () {
      _pushTimers.remove(ws);
      unawaited(syncWorkspace(ws));
    });
  }

  void _startAutoSync() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) {
      final ws = state.activeWorkspaceId;
      if (ws != null && !state.syncing) unawaited(syncWorkspace(ws));
    });
  }

  void _stopAutoSync() {
    _pollTimer?.cancel();
    _pollTimer = null;
    for (final timer in _pushTimers.values) {
      timer.cancel();
    }
    _pushTimers.clear();
  }

  void _onAuthChanged(SyncState sync) {
    final userId = sync.status == SyncStatus.signedIn ? sync.userId : null;
    if (userId == _userId) return;
    if (_userId != null) _onSignedOut();
    _userId = userId;
    if (userId != null) {
      state = state.copyWith(signedIn: true, clearError: true);
      _startAutoSync();
      _bootstrap();
    }
  }

  void _onSignedOut() {
    _stopAutoSync();
    _keyPair = null;
    _publicKeyB64 = null;
    _keypairLoading = null;
    _workspaceKeys.clear();
    _syncQueues.clear();
    state = const TeamState();
    // The key is restored from the server on the next sign-in.
    ref
        .read(secretStorageProvider)
        .delete(_privateKeyCacheKey)
        .catchError((_) {});
  }

  Future<void> _bootstrap() async {
    final userId = _userId;
    try {
      await _ensureKeypair();
    } catch (e) {
      // Still list the workspaces: they can be viewed without the key.
      if (_userId != userId) return;
      await refreshWorkspaces();
      if (_userId != userId) return;
      state = state.copyWith(error: _friendlyError(e));
      return;
    }
    if (_userId == userId) await refreshWorkspaces();
  }

  /// Makes sure [_keyPair] holds the account's key pair, or throws.
  ///
  /// Concurrent callers share one attempt, since two of them could otherwise
  /// both find no key and overwrite each other's new one.
  Future<void> _ensureKeypair() {
    if (_keyPair != null) return Future.value();
    return _keypairLoading ??= _loadKeypair().whenComplete(
      () => _keypairLoading = null,
    );
  }

  Future<void> _loadKeypair() async {
    final userId = _userId;
    final syncKey = _syncKey();
    if (userId == null || syncKey == null) throw StateError('not signed in');

    void checkSession() {
      if (_userId != userId) throw StateError('signed out');
    }

    final api = _api();
    final existing = await api.getUserKey();
    checkSession();

    final publicKey = existing.publicKey;
    if (!existing.hasKey || publicKey == null) {
      final kp = await TeamCrypto.generateKeypair();
      final wrapped = await TeamCrypto.wrapPrivateKeyForStorage(
        kp.privateKey,
        syncKey,
      );
      checkSession();
      await api.setUserKey(publicKey: kp.publicKey, wrappedPrivateKey: wrapped);
      checkSession();
      await _adoptPrivateKey(kp.privateKey, kp.publicKey);
      await _cachePrivateKey(kp.privateKey);
      return;
    }

    // The cache isn't tied to an account, so a key is only accepted if it
    // belongs to the public key the server has for this one.
    final cached = await _readCachedPrivateKey();
    checkSession();
    if (cached != null && await _adoptPrivateKey(cached, publicKey)) return;

    final wrapped = existing.wrappedPrivateKey;
    if (wrapped == null || wrapped.isEmpty) {
      throw StateError(
        'The sync server is too old to restore your team key on this device. '
        'Update the server and try again.',
      );
    }
    final String privateKey;
    try {
      privateKey = await TeamCrypto.unwrapPrivateKeyFromStorage(
        wrapped,
        syncKey,
      );
    } catch (_) {
      throw StateError('Your team key could not be decrypted.');
    }
    checkSession();
    if (!await _adoptPrivateKey(privateKey, publicKey)) {
      throw StateError('Your team key does not match your account.');
    }
    await _cachePrivateKey(privateKey);
  }

  /// Uses [privateKeyB64] if it is the counterpart of [publicKeyB64].
  Future<bool> _adoptPrivateKey(
    String privateKeyB64,
    String publicKeyB64,
  ) async {
    final userId = _userId;
    final SimpleKeyPair keyPair;
    try {
      keyPair = await X25519().newKeyPairFromSeed(base64Decode(privateKeyB64));
      final derived = await keyPair.extractPublicKey();
      if (base64Encode(derived.bytes) != publicKeyB64) return false;
    } catch (_) {
      return false;
    }
    if (_userId != userId) throw StateError('signed out');
    _keyPair = keyPair;
    _publicKeyB64 = publicKeyB64;
    state = state.copyWith(hasKey: true);
    return true;
  }

  Future<String?> _readCachedPrivateKey() async {
    try {
      return await ref.read(secretStorageProvider).read(_privateKeyCacheKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> _cachePrivateKey(String b64) async {
    try {
      await ref.read(secretStorageProvider).write(_privateKeyCacheKey, b64);
    } catch (_) {
      // Only a cache: it is fetched from the server again next time.
    }
  }

  SyncApi _api() {
    final sync = ref.read(syncControllerProvider.notifier);
    return SyncApi(
      serverUrl: sync.serverUrl.isEmpty ? defaultSyncServerUrl : sync.serverUrl,
      token: sync.token,
    );
  }

  SecretKey? _syncKey() {
    return ref.read(syncControllerProvider.notifier).syncKey;
  }

  Future<void> refreshWorkspaces() async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final list = await _api().listWorkspaces();
      list.sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(workspaces: list, busy: false);
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
    }
  }

  Future<void> createWorkspace(String name) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _ensureKeypair();
      final publicKey = _publicKeyB64;
      if (publicKey == null) throw StateError('not signed in');
      final wsKey = TeamCrypto.generateWorkspaceKey();
      final wrapped = await TeamCrypto.sealWorkspaceKey(
        workspaceKeyB64: wsKey,
        recipientPublicKeyB64: publicKey,
      );
      final created = await _api().createWorkspace(
        name: name,
        wrappedKey: wrapped,
      );
      _workspaceKeys[created.id] = SecretKey(base64Decode(wsKey));
      await refreshWorkspaces();
      state = state.copyWith(activeWorkspaceId: created.id, busy: false);
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
    }
  }

  Future<void> setActiveWorkspace(String? id) async {
    state = state.copyWith(
      activeWorkspaceId: id,
      clearActive: id == null,
      clearError: true,
    );
    if (id != null) {
      await syncWorkspace(id);
    }
  }

  Future<void> deleteWorkspace(String id) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _api().deleteWorkspace(id);
      _workspaceKeys.remove(id);
      _syncQueues.remove(id);
      _pushTimers.remove(id)?.cancel();
      final newMeta = Map<String, TeamSyncMeta>.from(state.syncMeta)
        ..remove(id);
      final newList = state.workspaces.where((w) => w.id != id).toList();
      state = state.copyWith(
        workspaces: newList,
        syncMeta: newMeta,
        activeWorkspaceId: state.activeWorkspaceId == id
            ? null
            : state.activeWorkspaceId,
        clearActive: state.activeWorkspaceId == id,
        busy: false,
      );
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
    }
  }

  Future<({String userId, String publicKey, String email})?> invite(
    String workspaceId,
    String email,
  ) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final r = await _api().invite(workspaceId, email);
      state = state.copyWith(busy: false);
      return r;
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
      return null;
    }
  }

  Future<bool> addMember({
    required String workspaceId,
    required String userId,
    required String publicKey,
    required String role,
  }) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final wsKey = await _unlockWorkspaceKey(workspaceId);
      final wrapped = await TeamCrypto.sealWorkspaceKey(
        workspaceKeyB64: base64Encode(await wsKey.extractBytes()),
        recipientPublicKeyB64: publicKey,
      );
      await _api().addMember(
        workspaceId,
        userId,
        role: role,
        wrappedKey: wrapped,
      );
      state = state.copyWith(busy: false);
      return true;
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<void> setMemberRole(
    String workspaceId,
    String userId,
    String role,
  ) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _api().setMemberRole(workspaceId, userId, role);
      state = state.copyWith(busy: false);
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
    }
  }

  Future<void> removeMember(String workspaceId, String userId) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _api().removeMember(workspaceId, userId);
      state = state.copyWith(busy: false);
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
    }
  }

  Future<bool> rotateWorkspaceKey(
    String workspaceId,
    List<WorkspaceMember> members,
  ) =>
      // Queued, so that no automatic sync runs while the key is changing.
      _enqueue(workspaceId, () => _rotateKey(workspaceId, members));

  Future<bool> _rotateKey(
    String workspaceId,
    List<WorkspaceMember> members,
  ) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      // Rotating replaces the shared snapshot, so it has to be up to date.
      await _doSync(workspaceId);
      final syncError = state.error;
      if (syncError != null) throw StateError(syncError);

      final newWsKeyB64 = TeamCrypto.generateWorkspaceKey();
      final newKey = SecretKey(base64Decode(newWsKeyB64));
      final local = await exportWorkspaceSnapshot(_db, workspaceId);
      final newEncrypted = await _encryptShared(local, newKey);

      final newMembers = <({String userId, String role, String wrappedKey})>[];
      for (final m in members) {
        final pk = m.publicKey;
        if (pk == null) continue;
        final wrapped = await TeamCrypto.sealWorkspaceKey(
          workspaceKeyB64: newWsKeyB64,
          recipientPublicKeyB64: pk,
        );
        newMembers.add((userId: m.userId, role: m.role, wrappedKey: wrapped));
      }

      final meta = state.syncMeta[workspaceId] ?? const TeamSyncMeta();
      await _api().pushWorkspaceSnapshot(
        workspaceId,
        meta.revision,
        newEncrypted,
      );
      await _api().keyRotate(workspaceId, newMembers);

      _workspaceKeys[workspaceId] = newKey;
      final newMeta = Map<String, TeamSyncMeta>.from(state.syncMeta);
      newMeta[workspaceId] = meta.copyWith(
        revision: meta.revision + 1,
        dirty: false,
        lastSyncedAt: DateTime.now(),
        lastPushedHash: '',
        hostIds: local.hosts.map((e) => e['id'] as String).toSet(),
        groupIds: local.groups.map((e) => e['id'] as String).toSet(),
        identityIds: local.identities.map((e) => e['id'] as String).toSet(),
        snippetIds: local.snippets.map((e) => e['id'] as String).toSet(),
      );
      await _setBase(workspaceId, local, meta.revision + 1);
      state = state.copyWith(syncMeta: newMeta, busy: false);
      return true;
    } catch (e) {
      state = state.copyWith(busy: false, error: _friendlyError(e));
      return false;
    }
  }

  Future<SecretKey> _unlockWorkspaceKey(String workspaceId) async {
    final cached = _workspaceKeys[workspaceId];
    if (cached != null) return cached;
    await _ensureKeypair();
    final keyPair = _keyPair;
    final userId = _userId;
    if (keyPair == null || userId == null) throw StateError('not signed in');

    final detail = await _api().getWorkspace(workspaceId);
    final wrapped = detail.members
        .where((m) => m.userId == userId)
        .firstOrNull
        ?.wrappedKey;
    if (wrapped == null || wrapped.isEmpty) {
      throw StateError('You have not been given the key of this workspace');
    }
    final wsKeyB64 = await TeamCrypto.openWorkspaceKey(
      wrappedWorkspaceKey: wrapped,
      keyPair: keyPair,
      senderPublicKeysB64: {
        ?_publicKeyB64,
        for (final m in detail.members) ?m.publicKey,
      },
    );
    if (_userId != userId) throw StateError('signed out');
    return _workspaceKeys[workspaceId] = SecretKey(base64Decode(wsKeyB64));
  }

  Future<void> syncWorkspace(String workspaceId) =>
      _enqueue(workspaceId, () => _doSync(workspaceId));

  /// Runs [action] once everything queued earlier for the workspace is done.
  Future<T> _enqueue<T>(String workspaceId, Future<T> Function() action) {
    final previous = _syncQueues[workspaceId] ?? Future<void>.value();
    final next = previous.then((_) => action());
    _syncQueues[workspaceId] = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _doSync(String workspaceId, {bool retryKey = true}) async {
    final userId = _userId;
    if (userId == null) return;
    void finish([Object? error]) {
      if (_userId != userId) return; // Signed out in the meantime.
      state = state.copyWith(
        syncing: false,
        error: error == null ? null : _friendlyError(error),
      );
    }

    state = state.copyWith(syncing: true, clearError: true);
    try {
      final key = await _unlockWorkspaceKey(workspaceId);
      final api = _api();

      // Retry when the server revision moves between fetch and push (409),
      // re-merging against the fresh remote each time instead of losing data.
      for (var attempt = 0; attempt < 3; attempt++) {
        var local = await exportWorkspaceSnapshot(_db, workspaceId);
        final meta = state.syncMeta[workspaceId] ?? const TeamSyncMeta();
        final remote = await api.fetchWorkspaceSnapshot(workspaceId);
        if (_userId != userId) return;
        var base = await _loadBase(workspaceId);

        // A baseline stored by an older version may come from another device.
        // Rows missing here were then never deleted, so they are kept.
        final baseIsCurrent =
            await _db.getSetting('syncBaseFormat.$workspaceId') ==
            _baseFormat;
        if (!baseIsCurrent) base = base?.onlyRowsIn(local);

        final remoteUnchanged =
            baseIsCurrent && remote.revision == meta.revision && base != null;

        if (remoteUnchanged) {
          if (!snapshotsEqual(local, base)) {
            if (await _pushWorkspace(
              workspaceId,
              key,
              local,
              remote.revision,
            )) {
              await _setBase(workspaceId, local, remote.revision + 1);
            } else {
              continue;
            }
          }
          finish();
          return;
        }

        final remoteHasBlob = remote.blob != null && remote.revision != 0;
        if (!remoteHasBlob && base == null) {
          if (!local.isEmpty) {
            if (await _pushWorkspace(workspaceId, key, local, 0)) {
              await _setBase(workspaceId, local, 1);
            } else {
              continue;
            }
          } else {
            _setMeta(workspaceId, meta.copyWith(revision: 0, dirty: false));
            await _setBase(workspaceId, local, 0);
          }
          finish();
          return;
        }

        final secrets = WorkspaceSecrets(_vault, await key.extractBytes());
        final (data: remoteData, outdated: secretsOutdated) = remoteHasBlob
            ? await secrets.open(
                await _decryptShared(remote.blob!, key),
                known: [?base, local],
              )
            : (data: SyncSnapshotData.empty(), outdated: false);
        // Also locks out older versions until they are updated.
        final outdated =
            secretsOutdated ||
            (remoteHasBlob && !_sharedMarker.hasMatch(remote.blob!));

        // Include edits made during the download, or importing the result
        // would undo them.
        local = await exportWorkspaceSnapshot(_db, workspaceId);
        if (_userId != userId) return;

        final result = mergeSnapshots(
          base: base ?? SyncSnapshotData.empty(),
          local: local,
          remote: remoteData,
        );
        final merged = result.merged;
        final mergedEqualsLocal = snapshotsEqual(merged, local);
        final mergedEqualsRemote = snapshotsEqual(merged, remoteData);

        if (!mergedEqualsLocal) {
          await _importWorkspace(
            workspaceId,
            merged,
            remote,
            deletions: result.deletions,
          );
        }

        if (!mergedEqualsRemote || outdated) {
          if (await _pushWorkspace(
            workspaceId,
            key,
            merged,
            remote.revision,
          )) {
            await _setBase(workspaceId, merged, remote.revision + 1);
          } else {
            continue;
          }
        } else {
          _setMeta(
            workspaceId,
            (state.syncMeta[workspaceId] ?? const TeamSyncMeta()).copyWith(
              revision: remote.revision,
              dirty: false,
              lastSyncedAt: remote.updatedAt,
            ),
          );
          await _setBase(workspaceId, merged, remote.revision);
        }
        finish();
        return;
      }
      finish();
    } on SecretBoxAuthenticationError catch (e) {
      // Another member rotated the key, so fetch the new one.
      _workspaceKeys.remove(workspaceId);
      if (retryKey) return _doSync(workspaceId, retryKey: false);
      finish(e);
    } catch (e) {
      finish(e);
    }
  }

  /// The encrypted form of a local snapshot that all members can read.
  Future<String> _encryptShared(SyncSnapshotData data, SecretKey key) async {
    final keyBytes = await key.extractBytes();
    final shared = await WorkspaceSecrets(_vault, keyBytes).seal(data);
    final encoded = buildPayload(shared, modifiedAt: DateTime.now()).encode();
    final encrypted = await Isolate.run(
      () => SyncCrypto.encryptString(encoded, SecretKey(keyBytes)),
    );
    return 'cx$_sharedFormat:$encrypted';
  }

  Future<SyncSnapshotData> _decryptShared(String blob, SecretKey key) async {
    final marker = _sharedMarker.firstMatch(blob);
    if (marker != null && int.parse(marker[1]!) > _sharedFormat) {
      throw StateError(
        'This workspace was saved by a newer version of Connexia. Update the '
        'app to sync it.',
      );
    }
    final encrypted = blob.substring(marker?.end ?? 0);
    return SyncPayload.decode(
      await _decryptRemote(encrypted, key),
    ).data.withoutPersonalFields();
  }

  Future<bool> _pushWorkspace(
    String workspaceId,
    SecretKey key,
    SyncSnapshotData data,
    int baseRevision,
  ) async {
    final encrypted = await _encryptShared(data, key);

    final meta = state.syncMeta[workspaceId] ?? const TeamSyncMeta();
    final actions = _diffActions(meta, data);

    try {
      await _api().pushWorkspaceSnapshot(
        workspaceId,
        baseRevision,
        encrypted,
        actions: actions,
      );
    } on SyncApiException catch (e) {
      if (e.statusCode == 409) return false;
      rethrow;
    }

    final hash = await _hashData(data);
    _setMeta(
      workspaceId,
      meta.copyWith(
        revision: baseRevision + 1,
        lastPushedHash: hash,
        dirty: false,
        lastSyncedAt: DateTime.now(),
        hostIds: data.hosts.map((e) => e['id'] as String).toSet(),
        groupIds: data.groups.map((e) => e['id'] as String).toSet(),
        identityIds: data.identities.map((e) => e['id'] as String).toSet(),
        snippetIds: data.snippets.map((e) => e['id'] as String).toSet(),
      ),
    );
    return true;
  }

  Future<void> _importWorkspace(
    String workspaceId,
    SyncSnapshotData data,
    SyncSnapshot fetch, {
    Map<String, Set<String>> deletions = const {},
  }) async {
    _suppressDirtyUntil = DateTime.now().add(const Duration(seconds: 2));
    await applyMergedWorkspaceSnapshot(
      _db,
      workspaceId,
      data,
      deletions: deletions,
    );
    final meta = state.syncMeta[workspaceId] ?? const TeamSyncMeta();
    _setMeta(
      workspaceId,
      meta.copyWith(
        revision: fetch.revision,
        dirty: false,
        lastSyncedAt: fetch.updatedAt,
        hostIds: data.hosts.map((e) => e['id'] as String).toSet(),
        groupIds: data.groups.map((e) => e['id'] as String).toSet(),
        identityIds: data.identities.map((e) => e['id'] as String).toSet(),
        snippetIds: data.snippets.map((e) => e['id'] as String).toSet(),
      ),
    );
  }

  Future<void> _setBase(
    String workspaceId,
    SyncSnapshotData data,
    int revision,
  ) async {
    await _db.setSetting(
      'syncBaseSnapshot.$workspaceId',
      jsonEncode(data.toJson()),
    );
    await _db.setSetting(
      'syncBaseRevision.$workspaceId',
      revision.toString(),
    );
    await _db.setSetting('syncBaseFormat.$workspaceId', _baseFormat);
  }

  Future<SyncSnapshotData?> _loadBase(String workspaceId) async {
    final raw = await _db.getSetting('syncBaseSnapshot.$workspaceId');
    if (raw == null || raw.isEmpty) return null;
    try {
      return SyncSnapshotData.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      ).withoutPersonalFields();
    } catch (_) {
      return null;
    }
  }

  void _setMeta(String id, TeamSyncMeta meta) {
    final newMeta = Map<String, TeamSyncMeta>.from(state.syncMeta);
    newMeta[id] = meta;
    state = state.copyWith(syncMeta: newMeta);
  }

  void markDirty(String workspaceId) {
    if (DateTime.now().isBefore(_suppressDirtyUntil)) return;
    final meta = state.syncMeta[workspaceId] ?? const TeamSyncMeta();
    _setMeta(workspaceId, meta.copyWith(dirty: true));
  }

  Future<List<AuditEvent>> fetchAudit(String workspaceId) async {
    try {
      return await _api().auditEvents(workspaceId);
    } catch (e) {
      state = state.copyWith(error: _friendlyError(e));
      return const [];
    }
  }

  List<({String action, String target})> _diffActions(
    TeamSyncMeta prev,
    SyncSnapshotData curr,
  ) {
    final actions = <({String action, String target})>[];
    final prevHosts = prev.hostIds;
    final currHosts = {for (final h in curr.hosts) h['id'] as String};
    for (final id in currHosts.difference(prevHosts)) {
      actions.add((action: 'host.create', target: id));
    }
    for (final id in prevHosts.difference(currHosts)) {
      actions.add((action: 'host.delete', target: id));
    }
    final prevGroups = prev.groupIds;
    final currGroups = {for (final g in curr.groups) g['id'] as String};
    for (final id in currGroups.difference(prevGroups)) {
      actions.add((action: 'group.create', target: id));
    }
    for (final id in prevGroups.difference(currGroups)) {
      actions.add((action: 'group.delete', target: id));
    }
    final prevIdentities = prev.identityIds;
    final currIdentities = {for (final i in curr.identities) i['id'] as String};
    for (final id in currIdentities.difference(prevIdentities)) {
      actions.add((action: 'key.create', target: id));
    }
    for (final id in prevIdentities.difference(currIdentities)) {
      actions.add((action: 'key.delete', target: id));
    }
    final prevSnippets = prev.snippetIds;
    final currSnippets = {for (final s in curr.snippets) s['id'] as String};
    for (final id in currSnippets.difference(prevSnippets)) {
      actions.add((action: 'snippet.create', target: id));
    }
    for (final id in prevSnippets.difference(currSnippets)) {
      actions.add((action: 'snippet.delete', target: id));
    }
    return actions;
  }

  Future<String> _hashData(SyncSnapshotData data) async {
    final json = jsonEncode(data.toJson());
    return Isolate.run(() async {
      final hash = await Sha256().hash(utf8.encode(json));
      return base64Encode(hash.bytes);
    });
  }

  Future<String> _decryptRemote(String blob, SecretKey key) async {
    final keyBytes = await key.extractBytes();
    return Isolate.run(
      () => SyncCrypto.decryptString(blob, SecretKey(keyBytes)),
    );
  }

  String _friendlyError(Object e) {
    if (e is SyncApiException) return e.message;
    if (e is StateError) return e.message;
    if (e is SecretBoxAuthenticationError) {
      return 'The key of this workspace is being changed. Try again shortly.';
    }
    return e.toString();
  }
}

final teamControllerProvider = NotifierProvider<TeamController, TeamState>(
  TeamController.new,
);

final activeWorkspaceIdProvider = Provider<String?>((ref) {
  return ref.watch(teamControllerProvider).activeWorkspaceId;
});
