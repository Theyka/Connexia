import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/ui/screens/hosts_screen.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:connexia/ui/theme/app_colors.dart';
import 'package:connexia/ui/theme/app_theme.dart';
import 'package:connexia/ui/widgets/host_details_panel.dart';
import 'package:connexia/ui/widgets/kit.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

  // The database needs real time, which testWidgets fakes.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      for (final name in ['alpha', 'beta', 'gamma', 'delta']) {
        await db.upsertGroup(GroupsCompanion.insert(id: name, name: name));
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          vaultProvider.overrideWithValue(Vault(InMemorySecretStorage())),
          secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: HostsScreen()),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  final panel = find.byType(GroupPanel);
  Finder card(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(HoverCard));
  // Next to the title, where nothing can be clicked.
  const empty = Offset(500, 40);

  Future<void> edit(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: card(name), matching: find.byIcon(Icons.more_horiz)),
    );
    await settle(tester);
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(panel, findsOneWidget);
  }

  testWidgets('it slides in and out, and a click next to it closes it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('New group'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(panel).dx, inExclusiveRange(1200 - 348, 1200));
    await settle(tester);
    expect(tester.getTopLeft(panel).dx, 1200 - 348);

    await tester.tapAt(empty);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(panel, findsOneWidget, reason: 'on its way out');
    await settle(tester);
    expect(panel, findsNothing);
    await finish(tester);
  });

  testWidgets('it asks before it drops what was typed', (tester) async {
    await pump(tester);
    await tester.tap(find.text('New group'));
    await settle(tester);
    final name = find.descendant(of: panel, matching: find.byType(TextField));
    await tester.enterText(name.first, 'Customers');

    await tester.tap(find.text('New host'));
    await settle(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await settle(tester);
    expect(find.byType(HostPanel), findsNothing);
    expect(find.text('Customers'), findsOneWidget);

    await tester.tapAt(empty);
    await settle(tester);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(panel, findsNothing);
    await finish(tester);
  });

  testWidgets('editing something else replaces it', (tester) async {
    await pump(tester);
    await edit(tester, 'alpha');
    await tester.tap(find.text('New host'));
    await settle(tester);
    expect(panel, findsNothing);
    expect(find.byType(HostPanel), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a double click opens the card although closing moves it', (
    tester,
  ) async {
    await pump(tester);
    await edit(tester, 'alpha');
    final before = tester.getCenter(card('delta'));
    await tester.tapAt(before);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(card('delta')).contains(before), isFalse);
    await tester.tapAt(before);
    await settle(tester);
    expect(find.text('This group is empty'), findsOneWidget);
    expect(find.text('delta'), findsWidgets);
    await finish(tester);
  });

  testWidgets('the icon of a group picks its color', (tester) async {
    await pump(tester);
    await edit(tester, 'alpha');
    await tester.tap(find.byTooltip('Change color'));
    await settle(tester);
    await tester.tap(find.byTooltip('Purple'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    final groups = (await tester.runAsync(db.allGroups))!;
    expect(
      groups.firstWhere((group) => group.id == 'alpha').color,
      hostColorOptions[3].toARGB32(),
    );
    await finish(tester);
  });
}
