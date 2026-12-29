import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/sync/team_controller.dart';
import 'package:connexia/ui/screens/hosts_screen.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:connexia/ui/widgets/host_details_panel.dart';
import 'package:connexia/ui/widgets/side_panel.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late Vault vault;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    vault = Vault(InMemorySecretStorage());
  });

  Future<Host> insertHost({String? groupId, String id = 'h1'}) async {
    await db.upsertHost(
      HostsCompanion.insert(
        id: id,
        name: 'web',
        address: '10.0.0.1',
        username: 'root',
        encryptedPassword: Value(await vault.encrypt('hunter2')),
        groupId: Value(groupId),
        notes: const Value('note'),
        favorite: const Value(true),
        workspaceId: const Value('ws'),
      ),
    );
    return (await db.findHostById(id))!;
  }

  group('duplicating', () {
    tearDown(() => db.close());

    test('a host keeps its credentials and workspace', () async {
      final host = await insertHost();
      await db.duplicateHost(host);
      final copy = (await db.select(db.hosts).get()).firstWhere(
        (h) => h.id != host.id,
      );
      expect(copy.name, 'web (copy)');
      expect(copy.workspaceId, 'ws');
      expect(copy.notes, 'note');
      expect(copy.favorite, isFalse);
      expect(await vault.decrypt(copy.encryptedPassword!), 'hunter2');
    });

    test('a group is copied with or without its hosts', () async {
      await db.upsertGroup(
        GroupsCompanion.insert(
          id: 'g1',
          name: 'prod',
          username: const Value('admin'),
          encryptedPassword: const Value('blob'),
        ),
      );
      final host = await insertHost(groupId: 'g1');
      await insertHost(id: 'other');
      final group = (await db.allGroups()).single;

      await db.duplicateGroup(group, withHosts: false);
      final copy = (await db.allGroups()).firstWhere((g) => g.id != 'g1');
      expect(copy.name, 'prod (copy)');
      expect(copy.username, 'admin');
      expect(copy.encryptedPassword, 'blob');
      expect(await db.select(db.hosts).get(), hasLength(2));

      await db.duplicateGroup(group, withHosts: true);
      final hosts = await db.select(db.hosts).get();
      expect(hosts, hasLength(3));
      final clone = hosts.firstWhere((h) => h.id != 'h1' && h.id != 'other');
      expect(clone.name, 'web');
      expect(clone.groupId, isNot(anyOf('g1', copy.id)));
      expect(clone.encryptedPassword, host.encryptedPassword);
    });
  });

  // The database and the encryption need real time, which testWidgets fakes.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          vaultProvider.overrideWithValue(vault),
          secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      ),
    );
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  testWidgets('editing a host keeps its password unless changed', (
    tester,
  ) async {
    final host = (await tester.runAsync(insertHost))!;
    await pump(
      tester,
      HostPanel(
        host: host,
        groups: const [],
        identities: const [],
        onClose: () {},
      ),
    );
    Future<String?> saved() => tester.runAsync<String?>(() async {
      final blob = (await db.findHostById('h1'))!.encryptedPassword;
      return blob == null ? null : await vault.decrypt(blob);
    });

    Future<void> type(String label, String text) async {
      final field = find.descendant(
        of: find.widgetWithText(AppTextField, label),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(field, text);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }

    expect(find.text('Saved. Type here to replace it'), findsOneWidget);
    await type('Name (optional)', 'renamed');
    final row = await tester.runAsync(() => db.findHostById('h1'));
    expect(row!.name, 'renamed');
    expect(await saved(), 'hunter2');

    await type('Password', 'changed');
    expect(await saved(), 'changed');
    await type('Password', '');
    expect(await saved(), 'hunter2');

    await tester.tap(find.text('Save password with host'));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(await saved(), isNull);
    await finish(tester);
  });

  testWidgets('search finds groups by name', (tester) async {
    await tester.runAsync(() async {
      await db.upsertGroup(
        GroupsCompanion.insert(id: 'g1', name: 'Production'),
      );
      await db.upsertHost(
        HostsCompanion.insert(
          id: 'h1',
          name: 'web',
          address: '10.0.0.1',
          username: 'root',
          groupId: const Value('g1'),
        ),
      );
    });
    await pump(tester, const HostsScreen());

    await tester.enterText(find.byType(TextField).first, 'produc');
    await settle(tester);
    expect(find.text('Production'), findsOneWidget);
    expect(find.text('web'), findsNothing);

    // Opening it must show its hosts even though none of them match.
    await tester.tap(find.text('Production'));
    await tester.tap(find.text('Production'));
    await settle(tester);
    expect(find.text('web'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('search shows the groups of the found hosts', (tester) async {
    await tester.runAsync(() async {
      for (final (id, name) in [('g1', 'Production'), ('g2', 'Staging')]) {
        await db.upsertGroup(GroupsCompanion.insert(id: id, name: name));
      }
      for (final (id, name, address, group) in [
        ('h1', 'web', '10.0.0.1', 'g1'),
        ('h2', 'db', '10.0.0.2', 'g1'),
        ('h3', 'test', '10.0.0.3', 'g2'),
      ]) {
        await db.upsertHost(
          HostsCompanion.insert(
            id: id,
            name: name,
            address: address,
            username: 'root',
            groupId: Value(group),
          ),
        );
      }
    });
    await pump(tester, const HostsScreen());

    for (final query in ['web', '10.0.0.1']) {
      await tester.enterText(find.byType(TextField).first, query);
      await settle(tester);
      expect(find.text('Production'), findsOneWidget);
      expect(find.text('Staging'), findsNothing);
      expect(find.text('web'), findsWidgets);
      expect(find.text('db'), findsNothing);
    }

    // The group opens with everything in it.
    await tester.tap(find.text('Production'));
    await tester.tap(find.text('Production'));
    await settle(tester);
    expect(find.text('web'), findsOneWidget);
    expect(find.text('db'), findsOneWidget);
    expect(find.text('test'), findsNothing);
    await finish(tester);
  });

  testWidgets('a new host is added to the active workspace', (tester) async {
    Future<void> create(String? workspace) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            vaultProvider.overrideWithValue(vault),
            activeWorkspaceIdProvider.overrideWithValue(workspace),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HostPanel(
                groups: const [],
                identities: const [],
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.enterText(find.byType(TextFormField).first, 'in $workspace');
      await tester.tap(find.text('Save host'));
      await settle(tester);
    }

    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await create('ws1');
    await create(null);
    final hosts = await tester.runAsync(() => db.select(db.hosts).get());
    expect(
      {for (final h in hosts!) h.name: h.workspaceId},
      {'in ws1': 'ws1', 'in null': null},
    );
    await finish(tester);
  });
}
