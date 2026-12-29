import 'package:connexia/core/crypto/secret_storage.dart';
import 'package:connexia/core/crypto/vault.dart';
import 'package:connexia/core/db/database.dart';
import 'package:connexia/core/ssh/host_key_store.dart';
import 'package:connexia/core/ssh/session_manager.dart';
import 'package:connexia/core/ssh/ssh_service.dart';
import 'package:connexia/core/sync/team_providers.dart';
import 'package:connexia/ui/screens/terminal_screen.dart';
import 'package:connexia/ui/state/nav.dart';
import 'package:connexia/ui/state/providers.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

class _Sessions extends SessionManager {
  _Sessions({
    required super.db,
    required super.vault,
    required super.ssh,
    required super.hostKeyStore,
  });

  final session = TerminalSession(
    id: '1',
    request: HostConnectionRequest(
      displayName: 'web-01',
      address: '10.0.0.5',
      port: 22,
      username: 'deploy',
    ),
    terminal: Terminal(),
    controller: TerminalController(),
  )..status = SessionStatus.connected;

  @override
  List<TerminalSession> get sessions => [session];
  @override
  String? get activeSessionId => session.id;

  void changed() => notifyListeners();
}

void main() {
  testWidgets('text fields next to the terminal keep the keyboard', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final sessions = _Sessions(
      db: db,
      vault: Vault(InMemorySecretStorage()),
      ssh: SshService(),
      hostKeyStore: HostKeyStore(db),
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        secretStorageProvider.overrideWithValue(InMemorySecretStorage()),
        sessionManagerProvider.overrideWith((ref) => sessions),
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
    container.read(appSectionProvider.notifier).state = AppSection.terminals;
    container.read(terminalSnippetsOpenProvider.notifier).state = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: TerminalScreen())),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    bool hasKeyboard(Finder field) => tester
        .widget<EditableText>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        )
        .focusNode
        .hasFocus;

    final search = find.widgetWithText(TextField, 'Search snippets');
    await tester.tap(search);
    await tester.pump();
    sessions.changed();
    await tester.pump();
    await tester.pump();
    expect(hasKeyboard(search), isTrue);

    await tester.tap(find.byTooltip('Find in terminal (Ctrl+Shift+F)'));
    await tester.pump();
    await tester.pump();
    final findField = find.widgetWithText(TextField, 'Find in terminal');
    expect(hasKeyboard(findField), isTrue);

    await tester.tap(find.byTooltip('Close (Esc)'));
    await tester.pump();
    await tester.pump();
    expect(findField, findsNothing);

    // Text without a key press, as RustDesk types it from a phone.
    final output = <String>[];
    sessions.session.terminal.onOutput = output.add;
    await tester.tap(find.byType(TerminalView));
    await tester.pump(const Duration(seconds: 1));
    Future<void> type(String text) async {
      tester.testTextInput.updateEditingValue(TextEditingValue(text: text));
      await tester.pump();
    }

    await type('l');
    await type('ls é😀');
    await type('ls é😀\r');
    expect(output.join(), 'ls é😀\r');
    await tester.pump(const Duration(seconds: 3));
    await type('ls');
    expect(output.join(), 'ls é😀\rls');
    output.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    expect(output.join(), 'a');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
