import 'dart:async';
import 'dart:convert';

import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/ssh/host_key_store.dart';
import 'package:connexia/core/ssh/session_manager.dart';
import 'package:connexia/core/ssh/ssh_service.dart';
import 'package:connexia/ui/screens/hosts_screen.dart';
import 'package:connexia/ui/screens/terminal_screen.dart';
import 'package:connexia/ui/state/nav.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:connexia/ui/theme/app_theme.dart';
import 'package:connexia/ui/widgets/kit.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

/// Keeps what is typed.
class _Shell implements SSHSession {
  final sent = <String>[];

  @override
  void write(Uint8List data) => sent.add(utf8.decode(data));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements SSHClient {
  _Client(this.session);

  final SSHSession session;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Opens sessions that do not connect, so a test can put a [_Shell] in them.
class _Ssh extends SshService {
  @override
  Future<SSHClient> connectClient({
    required String host,
    required int port,
    required String username,
    String? password,
    List<String> privateKeys = const [],
    String? passphrase,
    required Future<bool> Function(String keyType, String fingerprint)
    onVerifyHostKey,
    Completer<void>? cancel,
  }) async => throw StateError('no network in tests');
}

class _Sessions extends SessionManager {
  _Sessions({
    required super.db,
    required super.vault,
    required super.ssh,
    required super.hostKeyStore,
  });

  void changed() => notifyListeners();
}

const _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget screen, {
    SessionManager? sessions,
  }) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        vaultProvider.overrideWithValue(Vault(InMemorySecretStorage())),
        secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        if (sessions != null)
          sessionManagerProvider.overrideWith((ref) => sessions),
      ],
    );
    if (sessions != null) {
      container.read(appSectionProvider.notifier).state = AppSection.terminals;
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: screen),
        ),
      ),
    );
    await settle(tester);
    return container;
  }

  Future<void> finish(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  group('terminal', () {
    late _Sessions sessions;
    late TerminalSession session;
    late _Shell shell;
    late ProviderContainer container;

    Future<void> open(WidgetTester tester) async {
      sessions = _Sessions(
        db: db,
        vault: Vault(InMemorySecretStorage()),
        ssh: _Ssh(),
        hostKeyStore: HostKeyStore(db),
      );
      session = sessions.openSession(
        HostConnectionRequest(
          displayName: 'web-01',
          address: '10.0.0.5',
          port: 22,
          username: 'deploy',
        ),
      );
      container = await pump(
        tester,
        const TerminalScreen(),
        sessions: sessions,
      );
      shell = _Shell();
      session
        ..client = _Client(shell)
        ..shell = shell
        ..status = SessionStatus.connected;
      sessions.changed();
      await tester.pump(const Duration(seconds: 1));
      shell.sent.clear();
    }

    Future<void> close(WidgetTester tester) async {
      session
        ..client = null
        ..shell = null;
      await finish(tester, container);
    }

    Finder key(String label) => find.bySemanticsLabel(label);

    Future<void> doubleTap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 80));
    }

    Future<void> wait(WidgetTester tester) =>
        tester.pump(const Duration(seconds: 1));

    testWidgets('Ctrl is for one key, or locked', (tester) async {
      await open(tester);
      final ctrl = find.text('Ctrl');
      KeyLatch latch() => session.ctrlLatch.value;
      Color? color() => tester.widget<Text>(ctrl).style!.color;
      final offColor = color();

      await tester.tap(ctrl);
      await tester.pump();
      expect(color(), isNot(offColor));
      session.terminal.textInput('c');
      await tester.pump();
      expect(shell.sent, ['\x03']);
      expect(color(), offColor, reason: 'off right after the key');

      // Again at once: not a double tap.
      await tester.tap(ctrl);
      session.terminal.textInput('c');
      expect(shell.sent, ['\x03', '\x03']);
      expect(latch(), KeyLatch.off);
      await wait(tester);

      // It waits as long as it takes, and a second tap turns it off.
      await tester.tap(ctrl);
      await tester.pump(const Duration(seconds: 20));
      expect(latch(), KeyLatch.once);
      await tester.tap(ctrl);
      await wait(tester);
      expect(latch(), KeyLatch.off);

      await doubleTap(tester, ctrl);
      expect(latch(), KeyLatch.locked);
      shell.sent.clear();
      session.terminal
        ..textInput('a')
        ..textInput('b');
      expect(shell.sent, ['\x01', '\x02']);
      await wait(tester);
      await tester.tap(ctrl);
      await wait(tester);
      expect(latch(), KeyLatch.off);

      // A double tap unlocks as well and leaves nothing on.
      await doubleTap(tester, ctrl);
      await wait(tester);
      await doubleTap(tester, ctrl);
      expect(latch(), KeyLatch.off);
      await wait(tester);
      await close(tester);
    }, variant: _phones);

    testWidgets('Ctrl leaves arrows, answers and pasted text alone', (
      tester,
    ) async {
      await open(tester);
      await doubleTap(tester, find.text('Ctrl'));
      await tester.tap(key('Up'));
      expect(shell.sent.single, startsWith('\x1b['));
      await tester.tap(find.text('Ctrl'));
      await wait(tester);

      await tester.tap(find.text('Ctrl'));
      shell.sent.clear();
      // The server asks where the cursor is.
      session.terminal.write('\x1b[6n');
      expect(shell.sent.single, matches(RegExp(r'^\x1b\[\d+;\d+R$')));
      expect(session.ctrlLatch.value, KeyLatch.once);
      await wait(tester);
      await close(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('paste and copy', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          switch (call.method) {
            case 'Clipboard.getData':
              return clipboard == null ? null : {'text': clipboard};
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await open(tester);
      await tester.tap(key('Paste'));
      await tester.pump();
      expect(find.text('Nothing to paste'), findsOneWidget);
      expect(shell.sent, isEmpty);

      // The message covers the bar.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      clipboard = 'ls -la';
      await tester.tap(key('Paste'));
      await tester.pump();
      expect(shell.sent.join(), 'ls -la');

      expect(key('Copy'), findsNothing);
      session.terminal.write('\x1b[H\x1b[2Jhello world');
      await tester.pump();
      await tester.longPressAt(
        tester.getTopLeft(find.byType(TerminalView)) + const Offset(20, 20),
      );
      await tester.pump();
      await tester.tap(key('Copy'));
      await tester.pump();
      expect(clipboard, 'hello');
      expect(key('Copy'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await close(tester);
    }, variant: _phones);

    testWidgets('the keyboard key is always there and keeps it hidden', (
      tester,
    ) async {
      await open(tester);
      final hide = key('Hide keyboard');
      expect(tester.getBottomRight(hide).dx, inInclusiveRange(380, 402));
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(hide);
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);

      sessions.changed();
      await tester.pump();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tap(key('Show keyboard'));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(hide, findsOneWidget);
      await wait(tester);
      await close(tester);
    }, variant: _phones);
  });

  testWidgets('a phone shows a few of many groups and a list of all', (
    tester,
  ) async {
    await tester.runAsync(
      () => db.batch((batch) {
        batch.insertAll(db.groups, [
          for (var i = 0; i < 1000; i++)
            GroupsCompanion.insert(
              id: 'g$i',
              name: 'group ${'$i'.padLeft(3, '0')}',
            ),
        ]);
        batch.insert(
          db.hosts,
          HostsCompanion.insert(
            id: 'h',
            name: 'host',
            address: '10.0.0.1',
            username: 'root',
            groupId: const Value('g700'),
            lastConnected: Value(DateTime(2026)),
          ),
        );
      }),
    );
    final container = await pump(tester, const HostsScreen());
    final cards = [
      for (final text in tester.widgetList<CardText>(find.byType(CardText)))
        text.title,
    ];
    expect(cards, ['group 700', 'group 000', 'group 001', 'group 002', 'host']);
    // The hosts start on the first screen.
    expect(tester.getTopLeft(find.text('host')).dy, lessThan(600));

    await tester.tap(find.text('Show all'));
    await settle(tester);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search').last,
      '842',
    );
    await settle(tester);
    await tester.tap(find.text('group 842'));
    await settle(tester);
    expect(find.text('This group is empty'), findsOneWidget);
    await finish(tester, container);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
