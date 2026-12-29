import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/files/file_place.dart';
import 'package:connexia/core/sync/sync_api.dart';
import 'package:connexia/core/sync/sync_controller.dart';
import 'package:connexia/core/sync/team_controller.dart';
import 'package:connexia/ui/screens/hosts_screen.dart';
import 'package:connexia/ui/state/folder_view.dart';
import 'package:connexia/ui/state/nav.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:connexia/ui/state/ui_prefs.dart';
import 'package:connexia/ui/theme/app_theme.dart';
import 'package:connexia/ui/widgets/app_menu.dart';
import 'package:connexia/ui/widgets/file_pane.dart';
import 'package:connexia/ui/widgets/sidebar.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_sftp.dart';

void main() {
  // Longer than a double click.
  Future<void> pause(WidgetTester tester) => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 550)),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void size(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<(AppDatabase, ProviderContainer)> pump(
    WidgetTester tester,
    Widget child, {
    List<Override> overrides = const [],
  }) async {
    size(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final name in ['prod', 'test']) {
        await db.upsertGroup(GroupsCompanion.insert(id: name, name: name));
      }
    });
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        vaultProvider.overrideWithValue(Vault(InMemorySecretStorage())),
        secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: child),
        ),
      ),
    );
    await settle(tester);
    return (db, container);
  }

  Future<void> finish(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  testWidgets('a click selects a card and a double click opens it', (
    tester,
  ) async {
    final (db, container) = await pump(tester, const HostsScreen());
    int picked() => container.read(selectionBarProvider)?.count ?? 0;
    final prod = find.text('prod');
    final other = find.text('test');

    await tester.tap(prod);
    await tester.pump();
    expect(picked(), 1);
    await tester.tap(other);
    await tester.pump();
    expect(picked(), 1, reason: 'a click replaces the selection');
    expect(other, findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(prod);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(picked(), 2);

    await tester.tap(prod);
    await pause(tester);
    await tester.tap(prod);
    await tester.pump();
    expect(other, findsOneWidget, reason: 'two slow clicks do not open');

    await tester.tap(prod);
    await settle(tester);
    expect(other, findsNothing, reason: 'the group is open');
    expect(picked(), 0);
    await finish(tester, db);
  });

  testWidgets('files: a click selects, a double click opens or sends', (
    tester,
  ) async {
    size(tester);
    final folder = FolderView(
      RemotePlace(
        FakeSftp({
          '/etc/': Uint8List(0),
          '/etc/hosts': Uint8List(10),
          '/a.txt': Uint8List(1),
          '/b.txt': Uint8List(1),
        }),
      ),
      '/',
    );
    addTearDown(folder.dispose);
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: FilePane(
            folder: folder,
            tile: const SizedBox(),
            title: 'Server',
            placeName: 'the server',
            send: SendAction(
              icon: Icons.download,
              verb: 'Download',
              label: 'Download',
              send: (items) => sent.addAll(items.map((item) => item.name)),
            ),
            moreActions: const [],
            onDropped: (_) {},
            onDroppedFromOutside: (_) {},
            onError: (_) {},
          ),
        ),
      ),
    );
    await tester.runAsync(folder.list);
    await tester.pump();

    await tester.tap(find.text('a.txt'));
    await tester.pump();
    await tester.tap(find.text('b.txt'));
    await tester.pump();
    expect(folder.picked, {'b.txt'});
    await tester.tap(find.bySemanticsLabel('Select a.txt'));
    await tester.pump();
    expect(folder.picked, {'a.txt', 'b.txt'});

    await tester.tap(find.text('etc'));
    await tester.pump();
    expect(folder.path, '/');
    expect(folder.picked, isEmpty);
    expect(folder.pickedFolder, 'etc');

    await tester.tap(find.text('a.txt'));
    await tester.tap(find.text('a.txt'));
    await tester.pump();
    expect(sent, ['a.txt']);

    await tester.tap(find.text('etc'));
    await tester.tap(find.text('etc'));
    await settle(tester);
    expect(folder.path, '/etc');
    expect(find.text('hosts'), findsOneWidget);
  });

  Widget sidebar({ValueChanged<AppSection>? onSelect}) => Align(
    alignment: Alignment.centerLeft,
    child: Sidebar(
      current: AppSection.hosts,
      compact: false,
      onSelect: onSelect ?? (_) {},
      onToggle: () {},
    ),
  );

  testWidgets('without an account its button opens the settings', (
    tester,
  ) async {
    AppSection? opened;
    final (db, _) = await pump(
      tester,
      sidebar(onSelect: (section) => opened = section),
    );
    await tester.tap(find.text('Only on this device'));
    await tester.pump();
    expect(opened, AppSection.settings);
    await finish(tester, db);
  });

  testWidgets('the account menu has only workspaces and opens fast', (
    tester,
  ) async {
    final (db, container) = await pump(
      tester,
      sidebar(),
      overrides: [
        syncControllerProvider.overrideWith(_SignedIn.new),
        teamControllerProvider.overrideWith(_Teams.new),
      ],
    );
    final account = find.text('me@example.com');
    final top = tester.getTopLeft(account).dy;
    expect(top, greaterThan(tester.getBottomLeft(find.text('Settings')).dy));

    await tester.tap(account);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final items = find.byType(AppMenuItem<String>);
    expect(
      tester.widgetList<AppMenuItem<String>>(items).map((item) => item.label),
      ['Personal', 'Ops'],
    );
    final button = tester.getRect(
      find.ancestor(of: account, matching: find.byType(InkWell)).first,
    );
    final menu = tester.getRect(
      find.ancestor(of: items.first, matching: find.byType(Material)).first,
    );
    expect((menu.left, menu.width), (button.left, button.width));
    expect(tester.getBottomLeft(items.last).dy, lessThan(top - 8));

    await tester.tap(find.text('Ops'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    await tester.pump();
    expect(items, findsNothing);
    expect(container.read(activeWorkspaceIdProvider), 'w1');
    await finish(tester, db);
  });

  test('the sidebar stays as it was chosen', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    // Older versions closed it in sessions by themselves.
    await db.setSetting('ui.sidebarSessionCompact', 'true');
    final prefs = UiPrefs(db);
    await prefs.load();
    expect(prefs.compact, isFalse);
    prefs.setCompact(true);
    final again = UiPrefs(db);
    await again.load();
    expect(again.compact, isTrue);
  });
}

class _SignedIn extends SyncController {
  @override
  SyncState build() =>
      const SyncState(status: SyncStatus.signedIn, email: 'me@example.com');
}

class _Teams extends TeamController {
  @override
  TeamState build() => const TeamState(
    signedIn: true,
    workspaces: [
      WorkspaceSummary(
        id: 'w1',
        name: 'Ops',
        role: 'owner',
        memberCount: 2,
        keyVersion: 1,
      ),
    ],
  );

  @override
  Future<void> setActiveWorkspace(String? id) async =>
      state = state.copyWith(activeWorkspaceId: id, clearActive: id == null);
}
