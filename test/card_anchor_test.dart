import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/ui/screens/hosts_screen.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:connexia/ui/state/ui_prefs.dart';
import 'package:connexia/ui/theme/app_theme.dart';
import 'package:connexia/ui/widgets/card_anchor.dart';
import 'package:connexia/ui/widgets/host_details_panel.dart';
import 'package:connexia/ui/widgets/kit.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late WidgetRef ref;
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

  Future<void> pump(WidgetTester tester, {int hosts = 200}) async {
    tester.view
      ..physicalSize = const Size(1500, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => db.batch((batch) {
        batch.insertAll(db.groups, [
          for (var i = 0; i < 11; i++)
            GroupsCompanion.insert(id: 'g$i', name: 'group $i'),
        ]);
        batch.insertAll(db.hosts, [
          for (var i = 0; i < hosts; i++)
            HostsCompanion.insert(
              id: 'h$i',
              name: 'host-${'$i'.padLeft(3, '0')}',
              address: '10.0.0.$i',
              username: 'root',
            ),
        ]);
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          vaultProvider.overrideWithValue(Vault(InMemorySecretStorage())),
          secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, value, _) {
                ref = value;
                return const HostsScreen();
              },
            ),
          ),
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

  // The panel shows the name of the host too.
  Finder card(String name) => find.descendant(
    of: find.byType(AnchoredScrollView),
    matching: find.text(name),
  );
  double top(WidgetTester tester, String name) =>
      tester.getTopLeft(card(name)).dy;
  ScrollPosition scroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(AnchoredScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  /// Opens the panel with the request that the menus and buttons send.
  Future<void> edit(WidgetTester tester, String id) async {
    ref.read(hostEditorRequestProvider.notifier).state = HostEditorRequest(
      hostId: id,
    );
    await tester.pump();
  }

  testWidgets('a host stays where it is while the panel opens and closes', (
    tester,
  ) async {
    await pump(tester);
    scroll(tester).jumpTo(2600);
    await settle(tester);
    final name = tester
        .widgetList<CardText>(find.byType(CardText))
        .map((text) => text.title)
        .firstWhere(
          (title) => top(tester, title) > 300 && top(tester, title) < 600,
        );
    final before = top(tester, name);
    final left = tester.getTopLeft(card(name)).dx;
    final offset = scroll(tester).pixels;

    await edit(tester, 'h${int.parse(name.substring(5))}');
    // Already in the first frame, so nothing jumps.
    expect(top(tester, name), moreOrLessEquals(before, epsilon: 0.5));
    await settle(tester);
    expect(find.byType(HostPanel), findsOneWidget);
    expect(scroll(tester).pixels, isNot(moreOrLessEquals(offset, epsilon: 60)));
    expect(top(tester, name), moreOrLessEquals(before, epsilon: 0.5));

    await tester.tap(
      find.descendant(
        of: find.byType(HostPanel),
        matching: find.byTooltip('Close'),
      ),
    );
    await settle(tester);
    expect(find.byType(HostPanel), findsNothing);
    expect(top(tester, name), moreOrLessEquals(before, epsilon: 0.5));
    expect(tester.getTopLeft(card(name)).dx, left);
    expect(scroll(tester).pixels, moreOrLessEquals(offset, epsilon: 0.5));
    await finish(tester);
  });

  testWidgets('a click on another host keeps that one in place', (
    tester,
  ) async {
    await pump(tester);
    scroll(tester).jumpTo(2600);
    await settle(tester);
    await edit(tester, 'h100');
    await settle(tester);
    // It was not on the screen, so the page went there.
    expect(top(tester, 'host-100'), inInclusiveRange(200, 500));

    final other = tester
        .widgetList<CardText>(find.byType(CardText))
        .map((text) => text.title)
        .lastWhere((title) => top(tester, title) < 800);
    final before = top(tester, other);
    await tester.tap(card(other));
    await settle(tester);
    expect(find.byType(HostPanel), findsNothing);
    expect(top(tester, other), moreOrLessEquals(before, epsilon: 0.5));
    await finish(tester);
  });

  testWidgets('a row of the list view stays in place too', (tester) async {
    await pump(tester);
    ref.read(uiPrefsProvider.notifier).setHostList(true);
    await settle(tester);
    // The groups above take more rows next to the panel.
    scroll(tester).jumpTo(900);
    await settle(tester);
    const name = 'host-012';
    final before = top(tester, name);
    await edit(tester, 'h12');
    expect(scroll(tester).pixels, greaterThan(900));
    expect(top(tester, name), moreOrLessEquals(before, epsilon: 0.5));
    await settle(tester);
    expect(top(tester, name), moreOrLessEquals(before, epsilon: 0.5));
    await finish(tester);
  });

  testWidgets('a short page does not scroll past its end', (tester) async {
    await pump(tester, hosts: 4);
    await edit(tester, 'h3');
    expect(scroll(tester).pixels, 0);
    await settle(tester);
    expect(scroll(tester).pixels, 0);
    expect(card('host-003'), findsOneWidget);
    await finish(tester);
  });
}
