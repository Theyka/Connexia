import 'dart:convert';
import 'dart:io';

import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/sync/snapshot.dart';
import 'package:connexia/core/sync/sync_api.dart';
import 'package:connexia/core/sync/sync_controller.dart';
import 'package:connexia/core/sync/sync_crypto.dart';
import 'package:connexia/core/sync/team_controller.dart';
import 'package:connexia/core/sync/team_crypto.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Just enough of the sync server for the team features. The user id doubles as
/// the session token.
class _FakeServer {
  _FakeServer(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeServer> start() async =>
      _FakeServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final Map<String, Map<String, dynamic>> keys = {};
  final Map<String, Map<String, dynamic>> workspaces = {};
  final Map<String, ({int revision, String? blob})> blobs = {};

  Future<void> Function()? beforeDownload;

  String get url => 'http://127.0.0.1:${_server.port}/';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final user = request.headers
        .value('authorization')!
        .substring('Bearer '.length);
    final raw = await utf8.decodeStream(request);
    final body = raw.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    if (request.method == 'GET' && request.uri.path.endsWith('/sync')) {
      await beforeDownload?.call();
    }
    final (status, reply) = _route(
      '${request.method} ${request.uri.path}',
      user,
      body,
    );
    request.response.statusCode = status;
    request.response.write(jsonEncode(reply));
    await request.response.close();
  }

  (int, Object) _route(String route, String user, Map<String, dynamic> body) {
    if (route == 'GET /api/me/key') {
      return (200, {'hasKey': keys.containsKey(user), ...?keys[user]});
    }
    if (route == 'POST /api/me/key') {
      keys[user] = body;
      return (200, {'saved': true});
    }
    if (route == 'GET /api/workspaces') {
      return (200, {'workspaces': workspaces.values.map(_summary).toList()});
    }
    if (route == 'POST /api/workspaces') {
      final id = 'ws${workspaces.length}';
      workspaces[id] = {
        'id': id,
        'name': body['name'],
        'keyVersion': 1,
        'members': [
          {
            'userId': user,
            'email': user,
            'role': 'owner',
            'wrappedKey': body['wrappedKey'],
          },
        ],
      };
      return (201, _summary(workspaces[id]!));
    }

    final parts = route.split(' ').last.split('/').skip(3).toList();
    final ws = workspaces[parts.first]!;
    final members = ws['members'] as List;
    switch (parts.skip(1).firstOrNull) {
      case null:
        return (
          200,
          {
            ..._summary(ws),
            'members': [
              for (final m in members)
                {
                  ...m as Map,
                  'publicKey': keys[m['userId']]?['publicKey'],
                  if (m['userId'] != user) 'wrappedKey': null,
                },
            ],
          },
        );
      case 'members':
        members.add({'userId': parts[2], 'email': parts[2], ...body});
        return (200, {'ok': true});
      case 'key-rotate':
        ws['members'] = [
          for (final m in body['members'] as List)
            {...m as Map, 'email': m['userId']},
        ];
        return (200, {'keyVersion': 2});
      case 'sync':
        final current = blobs[ws['id']] ?? (revision: 0, blob: null);
        if (route.startsWith('GET')) {
          return (200, {'revision': current.revision, 'blob': current.blob});
        }
        if (body['revision'] != current.revision) {
          return (409, {'error': 'revision conflict'});
        }
        final revision = current.revision + 1;
        blobs[ws['id'] as String] = (
          revision: revision,
          blob: body['blob'] as String,
        );
        return (200, {'revision': revision});
    }
    return (404, {'error': 'not found'});
  }

  Map<String, dynamic> _summary(Map<String, dynamic> ws) => {
    'id': ws['id'],
    'name': ws['name'],
    'role': 'owner',
    'myRole': 'owner',
    'memberCount': (ws['members'] as List).length,
    'keyVersion': ws['keyVersion'],
    'createdBy': 'alice',
  };
}

/// A sync controller that is signed in from the start.
class _SignedInSync extends SyncController {
  _SignedInSync(this.url, this.userId, this.key);

  final String url;
  final String userId;
  final SecretKey key;

  @override
  SyncState build() => SyncState(
    status: SyncStatus.signedIn,
    serverUrl: url,
    email: userId,
    userId: userId,
  );

  @override
  String get serverUrl => url;
  @override
  String? get token => userId;
  @override
  SecretKey? get syncKey => key;

  void endSession() => state = SyncState(serverUrl: url);
}

class _Device {
  _Device(this.container, this.db, this.storage);

  final ProviderContainer container;
  final AppDatabase db;
  final SecretStorage storage;

  Vault get vault => container.read(vaultProvider);
  TeamController get team => container.read(teamControllerProvider.notifier);
  TeamState get state => container.read(teamControllerProvider);

  Future<void> settle() async {
    for (var i = 0; i < 200 && !(state.hasKey && !state.busy); i++) {
      if (state.error != null) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }
}

void main() {
  group('TeamCrypto', () {
    Future<SimpleKeyPair> pair(String privateKey) =>
        X25519().newKeyPairFromSeed(base64Decode(privateKey));

    test('a sealed key opens only for its recipient', () async {
      final bob = await TeamCrypto.generateKeypair();
      final eve = await TeamCrypto.generateKeypair();
      final workspaceKey = TeamCrypto.generateWorkspaceKey();
      final sealed = await TeamCrypto.sealWorkspaceKey(
        workspaceKeyB64: workspaceKey,
        recipientPublicKeyB64: bob.publicKey,
      );
      expect(
        await TeamCrypto.openWorkspaceKey(
          wrappedWorkspaceKey: sealed,
          keyPair: await pair(bob.privateKey),
          senderPublicKeysB64: const [],
        ),
        workspaceKey,
      );
      await expectLater(
        TeamCrypto.openWorkspaceKey(
          wrappedWorkspaceKey: sealed,
          keyPair: await pair(eve.privateKey),
          senderPublicKeysB64: [bob.publicKey],
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('keys from older versions open with the sender\'s key', () async {
      final alice = await TeamCrypto.generateKeypair();
      final bob = await TeamCrypto.generateKeypair();
      final workspaceKey = TeamCrypto.generateWorkspaceKey();
      final legacy = await SyncCrypto.encryptString(
        workspaceKey,
        await TeamCrypto.sharedSecret(
          keyPair: await pair(alice.privateKey),
          remotePublicKeyB64: bob.publicKey,
        ),
      );
      expect(
        await TeamCrypto.openWorkspaceKey(
          wrappedWorkspaceKey: legacy,
          keyPair: await pair(bob.privateKey),
          senderPublicKeysB64: [bob.publicKey, alice.publicKey],
        ),
        workspaceKey,
      );
    });
  });

  group('TeamController', () {
    late _FakeServer server;

    setUp(() async {
      server = await _FakeServer.start();
      addTearDown(server.close);
    });

    Future<_Device> device(String user, {SecretStorage? storage}) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final secrets = storage ?? InMemorySecretStorage();
      final key = SecretKey(utf8.encode(user.padRight(32, '.')));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          secretStorageProvider.overrideWithValue(secrets),
          syncControllerProvider.overrideWith(
            () => _SignedInSync(server.url, user, key),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final result = _Device(container, db, secrets);
      await result.settle();
      return result;
    }

    Future<String> createWorkspace(_Device device) async {
      await device.team.createWorkspace('ops');
      expect(device.state.error, isNull);
      return device.state.activeWorkspaceId!;
    }

    test('works when already signed in, also on a second device', () async {
      final laptop = await device('alice');
      expect(laptop.state.signedIn, isTrue);
      final ws = await createWorkspace(laptop);

      final desktop = await device('alice');
      expect(desktop.state.workspaces.single.id, ws);
      await desktop.team.setActiveWorkspace(ws);
      expect(desktop.state.error, isNull);
      expect(server.keys, hasLength(1));
    });

    test('invited members can read the workspace, also after the key was '
        'rotated', () async {
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await alice.db.upsertHost(
        HostsCompanion.insert(
          id: 'h1',
          name: 'web',
          address: '10.0.0.1',
          username: 'root',
          workspaceId: Value(ws),
        ),
      );
      await alice.team.syncWorkspace(ws);
      expect(alice.state.error, isNull);

      final added = await alice.team.addMember(
        workspaceId: ws,
        userId: 'bob',
        publicKey: server.keys['bob']!['publicKey'] as String,
        role: 'member',
      );
      expect(added, isTrue);
      await bob.team.syncWorkspace(ws);
      expect(bob.state.error, isNull);
      expect((await bob.db.allHostsInScope(ws)).single.address, '10.0.0.1');

      final members = (await SyncApi(
        serverUrl: server.url,
        token: 'alice',
      ).getWorkspace(ws)).members;
      expect(await alice.team.rotateWorkspaceKey(ws, members), isTrue);
      // The old key no longer works; it is replaced on the next attempt.
      await bob.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);
      expect(bob.state.error, isNull);
    });

    Future<void> addHost(_Device device, String ws, String password) async =>
        device.db.upsertHost(
          HostsCompanion.insert(
            id: 'h1',
            name: 'web',
            address: '10.0.0.1',
            username: 'root',
            encryptedPassword: Value(await device.vault.encrypt(password)),
            workspaceId: Value(ws),
          ),
        );

    Future<String> password(_Device device) async => device.vault.decrypt(
      (await device.db.findHostById('h1'))!.encryptedPassword!,
    );

    Future<void> invite(_Device owner, String ws, String user) =>
        owner.team.addMember(
          workspaceId: ws,
          userId: user,
          publicKey: server.keys[user]!['publicKey'] as String,
          role: 'member',
        );

    test('every member can use the saved passwords and keys', () async {
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await invite(alice, ws, 'bob');
      await addHost(alice, ws, 'secret');
      await alice.db.upsertIdentity(
        IdentitiesCompanion.insert(
          id: 'i1',
          name: 'key',
          encryptedKeyPem: await alice.vault.encrypt('pem'),
          workspaceId: Value(ws),
        ),
      );
      await alice.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);
      expect(await password(bob), 'secret');
      final identity = (await bob.db.allIdentities()).single;
      expect(await bob.vault.decrypt(identity.encryptedKeyPem), 'pem');

      // Nothing changed, so nothing may be pushed again.
      final revision = server.blobs[ws]!.revision;
      await bob.team.syncWorkspace(ws);
      await alice.team.syncWorkspace(ws);
      expect(server.blobs[ws]!.revision, revision);

      await addHost(bob, ws, 'changed');
      await bob.team.syncWorkspace(ws);
      await alice.team.syncWorkspace(ws);
      expect(await password(alice), 'changed');

      final members = (await SyncApi(
        serverUrl: server.url,
        token: 'alice',
      ).getWorkspace(ws)).members;
      expect(await alice.team.rotateWorkspaceKey(ws, members), isTrue);
      await bob.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);
      expect(bob.state.error, isNull);
      expect(await password(bob), 'changed');
    });

    test('passwords shared by an older version become readable', () async {
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await invite(alice, ws, 'bob');
      await addHost(alice, ws, 'secret');

      // What the older version left behind on the server and on this device.
      final legacy = await exportWorkspaceSnapshot(alice.db, ws);
      final detail = await SyncApi(
        serverUrl: server.url,
        token: 'alice',
      ).getWorkspace(ws);
      final pair = await X25519().newKeyPairFromSeed(
        base64Decode((await alice.storage.read('connexia_team_private_key'))!),
      );
      final key = await TeamCrypto.openWorkspaceKey(
        wrappedWorkspaceKey: detail.members.first.wrappedKey!,
        keyPair: pair,
        senderPublicKeysB64: const [],
      );
      server.blobs[ws] = (
        revision: 1,
        blob: await SyncCrypto.encryptString(
          buildPayload(legacy).encode(),
          SecretKey(base64Decode(key)),
        ),
      );
      await alice.db.setSetting(
        'syncBaseSnapshot.$ws',
        jsonEncode(legacy.toJson()),
      );
      await alice.db.setSetting('syncBaseFormat.$ws', '');

      // Bob can't read it yet and must not break it either. He only marks it,
      // so that older versions can no longer write to it.
      await bob.team.syncWorkspace(ws);
      expect(server.blobs[ws]!.revision, 2);
      expect(server.blobs[ws]!.blob, startsWith('cx2:'));
      await alice.team.syncWorkspace(ws);
      expect(server.blobs[ws]!.revision, 3);
      await bob.team.syncWorkspace(ws);
      expect(await password(bob), 'secret');
      expect(await password(alice), 'secret');
    });

    test(
      'older versions cannot decode a workspace, so they never push',
      () async {
        final alice = await device('alice');
        final ws = await createWorkspace(alice);
        await addHost(alice, ws, 'secret');
        await alice.team.syncWorkspace(ws);
        // The first thing they do with what they downloaded.
        expect(
          () => base64Decode(server.blobs[ws]!.blob!),
          throwsFormatException,
        );
      },
    );

    test('data of a newer version is left alone', () async {
      final alice = await device('alice');
      final ws = await createWorkspace(alice);
      await addHost(alice, ws, 'secret');
      await alice.team.syncWorkspace(ws);
      server.blobs[ws] = (revision: 9, blob: 'cx3:whatever');
      await alice.team.syncWorkspace(ws);
      expect(alice.state.error, contains('newer version'));
      expect(server.blobs[ws]!.revision, 9);
    });

    test('changes reach other members without syncing by hand', () async {
      final push = TeamController.pushDelay;
      final poll = TeamController.pollInterval;
      TeamController.pushDelay = const Duration(milliseconds: 20);
      TeamController.pollInterval = const Duration(milliseconds: 50);
      addTearDown(() {
        TeamController.pushDelay = push;
        TeamController.pollInterval = poll;
      });
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await invite(alice, ws, 'bob');
      await bob.team.setActiveWorkspace(ws);

      await addHost(alice, ws, 'secret');
      for (var i = 0; i < 200; i++) {
        if (await bob.db.findHostById('h1') != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await password(bob), 'secret');

      // Once everyone has it, it must stay quiet.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final revision = server.blobs[ws]!.revision;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(server.blobs[ws]!.revision, revision);
    });

    test('an edit made during a sync is kept', () async {
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await invite(alice, ws, 'bob');
      await addHost(alice, ws, 'secret');
      await alice.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);

      await alice.db.upsertSnippet(
        SnippetsCompanion.insert(
          id: 's1',
          title: 'new',
          command: 'ls',
          workspaceId: Value(ws),
        ),
      );
      await alice.team.syncWorkspace(ws);
      server.beforeDownload = () async {
        server.beforeDownload = null;
        await addHost(bob, ws, 'edited');
      };
      await bob.team.syncWorkspace(ws);
      expect(await bob.db.allSnippets(), hasLength(1));
      expect(await password(bob), 'edited');
      await alice.team.syncWorkspace(ws);
      expect(await password(alice), 'edited');
    });

    test('when a member last connected stays private', () async {
      final alice = await device('alice');
      final bob = await device('bob');
      final ws = await createWorkspace(alice);
      await invite(alice, ws, 'bob');
      await addHost(alice, ws, 'secret');
      await alice.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);

      final revision = server.blobs[ws]!.revision;
      final time = DateTime(2025, 1, 2);
      await bob.db.updateHostLastConnected('h1', time);
      await bob.team.syncWorkspace(ws);
      expect(server.blobs[ws]!.revision, revision);

      await addHost(alice, ws, 'changed');
      await alice.team.syncWorkspace(ws);
      await bob.team.syncWorkspace(ws);
      expect(await password(bob), 'changed');
      expect((await bob.db.findHostById('h1'))!.lastConnected, time);
      expect((await alice.db.findHostById('h1'))!.lastConnected, isNull);
    });

    test('a baseline from another device does not delete the rows', () async {
      final laptop = await device('alice');
      final ws = await createWorkspace(laptop);
      await addHost(laptop, ws, 'secret');
      await laptop.team.syncWorkspace(ws);

      // Older versions copied it through the personal sync.
      final desktop = await device('alice');
      await desktop.db.setSetting(
        'syncBaseSnapshot.$ws',
        (await laptop.db.getSetting('syncBaseSnapshot.$ws'))!,
      );
      await desktop.team.syncWorkspace(ws);
      await laptop.team.syncWorkspace(ws);
      expect(await desktop.db.findHostById('h1'), isNotNull);
      expect(await laptop.db.findHostById('h1'), isNotNull);

      // Really deleting it still works.
      await desktop.db.deleteHost('h1');
      await desktop.team.syncWorkspace(ws);
      await laptop.team.syncWorkspace(ws);
      expect(await laptop.db.findHostById('h1'), isNull);

      final personal = await exportSnapshot(laptop.db);
      expect(personal.settings.keys.where((k) => k.contains(ws)), isEmpty);
    });

    test('ignores a cached key of another account', () async {
      final shared = InMemorySecretStorage();
      await device('alice', storage: shared);
      final bob = await device('bob', storage: shared);
      await createWorkspace(bob);
      expect(
        server.keys['bob']!['publicKey'],
        isNot(server.keys['alice']!['publicKey']),
      );
    });

    test('signing out forgets the key', () async {
      final alice = await device('alice');
      const cacheKey = 'connexia_team_private_key';
      expect(await alice.storage.read(cacheKey), isNotNull);
      (alice.container.read(syncControllerProvider.notifier) as _SignedInSync)
          .endSession();
      await Future<void>.delayed(Duration.zero);
      expect(alice.state.signedIn, isFalse);
      expect(alice.state.hasKey, isFalse);
      expect(await alice.storage.read(cacheKey), isNull);
    });
  });
}
