import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/ssh/host_credentials.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a VNC host without a username keeps its saved password', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final vault = Vault(InMemorySecretStorage());
    await db
        .into(db.hosts)
        .insert(
          HostsCompanion.insert(
            id: 'h1',
            name: 'Screen',
            address: '10.0.0.5',
            port: const Value(5900),
            username: '',
            protocol: const Value('vnc'),
            authType: const Value('password'),
            encryptedPassword: Value(await vault.encrypt('secret')),
          ),
        );
    final host = await db.select(db.hosts).getSingle();
    final credentials = await resolveHostCredentials(db, vault, host);
    expect(credentials.username, isEmpty);
    expect(credentials.password, 'secret');
  });
}
