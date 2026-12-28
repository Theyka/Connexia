import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/host_protocol.dart';
import 'package:connexia/core/remote/key_mapping.dart';
import 'package:connexia/core/remote/remote_session.dart';
import 'package:connexia/core/sync/team_providers.dart';
import 'package:connexia/ui/screens/remote_screen.dart';
import 'package:connexia/ui/screens/snippets_screen.dart';
import 'package:connexia/ui/state/nav.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Keys implements RemoteClient {
  final List<(int? scancode, bool down)> events = [];
  final StringBuffer typed = StringBuffer();

  @override
  void sendKey(RemoteKeyEvent event, bool down) {
    events.add((event.scancode, down));
    if (!down) return;
    if (event.scancode == 0x1C) typed.write('\n');
    if (event.scancode == null && event.unicode != null) {
      typed.writeCharCode(event.unicode!);
    }
  }

  @override
  void sendPointer(int buttons, int x, int y) {}
  @override
  void sendWheel(int buttons, int x, int y, int delta) {}
  @override
  void sendClipboard(String text) {}
  @override
  void cancelClipboardTransfer() {}
  @override
  void setVisible(bool visible) {}
  @override
  void close() {}
}

const _win = 0x5B;
const _winScancode = 0x5B;

void main() {
  late _Keys keys;
  late RemoteSession session;
  late ProviderContainer container;
  late List<bool> locks;

  const channel = MethodChannel('connexia/keyboard');

  Future<void> pump(WidgetTester tester) async {
    keys = _Keys();
    locks = [];
    session = RemoteSession(
      id: 'r1',
      title: 'Test',
      protocol: HostProtocol.rdp,
      width: 100,
      height: 100,
    )..status = RemoteStatus.connected;
    session.attachClient(keys);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      locks.add(call.arguments as bool);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    container = ProviderContainer(
      overrides: [
        remoteManagerProvider.overrideWith(
          (ref) => RemoteSessionManager()..addSessionForTesting(session),
        ),
        secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        scopedSnippetsProvider.overrideWith(
          (ref) => Stream.value([
            Snippet(
              id: 's1',
              title: 'Greeting',
              command: 'echo hi',
              createdAt: DateTime(2026),
            ),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(appSectionProvider.notifier).state = AppSection.remotes;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: RemoteScreen())),
      ),
    );
    await tester.pump();
  }

  Future<void> systemKey(WidgetTester tester, int key, bool down) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('systemKey', {'key': key, 'down': down}),
        ),
        (_) {},
      );

  testWidgets('the Windows keyboard lock follows focus and connection', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pump();
      expect(locks, [true]);

      await systemKey(tester, _win, true);
      expect(keys.events, [(_winScancode, true)]);

      // Leaving the section gives the keyboard back and releases held keys.
      container.read(appSectionProvider.notifier).state = AppSection.hosts;
      await tester.pump();
      expect(locks, [true, false]);
      expect(keys.events.last, (_winScancode, false));

      container.read(appSectionProvider.notifier).state = AppSection.remotes;
      await tester.pump();
      expect(locks, [true, false, true]);

      session.markDisconnected(null);
      await tester.pump();
      expect(locks.last, isFalse);
      session.markConnected();
      await tester.pump();
      expect(locks.last, isTrue);

      await tester.pumpWidget(const SizedBox());
      expect(locks.last, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Ctrl+Alt+Del is pressed and released', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Send Ctrl+Alt+Del'));
    expect(keys.events, [
      (0x1D, true),
      (0x38, true),
      (0x53, true),
      (0x53, false),
      (0x38, false),
      (0x1D, false),
    ]);
  });

  testWidgets('snippets are typed on the remote host, one after the other', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Greeting'), findsNothing);
    container.read(terminalSnippetsOpenProvider.notifier).state = true;
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Greeting'));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('Greeting'));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(keys.typed.toString(), 'echo hiecho hi');
  });

  testWidgets('a snippet can be edited without leaving the session', (
    tester,
  ) async {
    await pump(tester);
    container.read(snippetEditorRequestProvider.notifier).state =
        const SnippetEditorRequest(snippetId: 's1');
    await tester.pump();
    await tester.pump();
    expect(find.byType(SnippetEditorPanel), findsOneWidget);
    expect(container.read(snippetEditorRequestProvider), isNull);
  });
}
