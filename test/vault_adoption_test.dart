import 'dart:convert';

import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/sync/sync_controller.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    "adopting the account's vault key keeps local secrets readable",
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = InMemorySecretStorage();
      final vault = Vault(storage);
      final other = Vault(InMemorySecretStorage());

      await db.upsertHost(
        HostsCompanion.insert(
          id: 'local',
          name: 'local',
          address: 'a',
          username: 'u',
          encryptedPassword: Value(await vault.encrypt('local password')),
        ),
      );
      await db.upsertHost(
        HostsCompanion.insert(
          id: 'synced',
          name: 'synced',
          address: 'b',
          username: 'u',
          encryptedPassword: Value(await other.encrypt('synced password')),
        ),
      );
      await db.upsertGroup(
        GroupsCompanion.insert(
          id: 'g',
          name: 'g',
          encryptedPassword: Value(await vault.encrypt('group password')),
        ),
      );
      await db.upsertIdentity(
        IdentitiesCompanion.insert(
          id: 'i',
          name: 'i',
          encryptedKeyPem: await vault.encrypt('pem'),
        ),
      );

      // A signed-in account whose synced settings carry another vault key.
      await db.setSetting('syncServerUrl', 'http://127.0.0.1:1');
      await db.setSetting('syncEmail', 'user@example.com');
      await db.setSetting('syncUserId', 'u1');
      await db.setSetting('vaultMasterKey', (await other.exportKey())!);
      await storage.write('connexia_sync_token', 'token');
      await storage.write(
        'connexia_sync_key',
        await vault.encrypt(base64Encode(List.filled(32, 1))),
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          vaultProvider.overrideWithValue(vault),
          secretStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);
      container.listen(syncControllerProvider, (_, _) {});
      for (var i = 0; i < 200; i++) {
        if (container.read(syncControllerProvider).status ==
            SyncStatus.signedIn) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        container.read(syncControllerProvider).status,
        SyncStatus.signedIn,
      );

      expect(await vault.exportKey(), await other.exportKey());
      Future<String> password(String id) async =>
          vault.decrypt((await db.findHostById(id))!.encryptedPassword!);
      expect(await password('local'), 'local password');
      expect(await password('synced'), 'synced password');
      final group = (await db.allGroups()).single;
      expect(await vault.decrypt(group.encryptedPassword!), 'group password');
      final identity = (await db.allIdentities()).single;
      expect(await vault.decrypt(identity.encryptedKeyPem), 'pem');

      // Still signed in after the next start.
      final wrapped = await storage.read('connexia_sync_key');
      expect(await vault.decrypt(wrapped!), base64Encode(List.filled(32, 1)));
    },
  );
}
