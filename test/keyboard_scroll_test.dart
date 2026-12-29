import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  for (final physics in const [
    BouncingScrollPhysics(),
    ClampingScrollPhysics(),
  ]) {
    testWidgets('the terminal stays at the end while the keyboard goes away '
        '(${physics.runtimeType})', (tester) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final terminal = Terminal(maxLines: 1000);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final height = ValueNotifier(400.0);
      addTearDown(height.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ScrollConfiguration(
              behavior: const ScrollBehavior().copyWith(physics: physics),
              child: ValueListenableBuilder(
                valueListenable: height,
                builder: (context, value, child) =>
                    SizedBox(width: 390, height: value, child: child),
                child: TerminalView(
                  terminal,
                  autoResize: false,
                  hardwareKeyboardOnly: true,
                  scrollController: scroll,
                ),
              ),
            ),
          ),
        ),
      );
      final line = tester
          .state<TerminalViewState>(find.byType(TerminalView))
          .renderTerminal
          .lineHeight;
      void resize() => terminal.resize(40, height.value ~/ line);
      void expectAtEnd() => expect(
        scroll.offset,
        moreOrLessEquals(scroll.position.maxScrollExtent, epsilon: 0.5),
      );

      resize();
      terminal.write(List.generate(200, (i) => 'line $i').join('\r\n'));
      await tester.pumpAndSettle();
      expectAtEnd();

      while (height.value < 736) {
        height.value = (height.value + 7.3).clamp(0, 736);
        await tester.pump(const Duration(milliseconds: 16));
        expectAtEnd();
      }
      // The bottom bar of the app comes back.
      height.value -= 84;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expectAtEnd();
      }
      resize();
      await tester.pump(const Duration(seconds: 1));
      terminal.write('\r\nnew output');
      await tester.pump(const Duration(seconds: 1));
      expectAtEnd();

      // Reading older output is not interrupted.
      scroll.jumpTo(500);
      await tester.pump();
      terminal.write('\r\nmore output');
      await tester.pump(const Duration(seconds: 1));
      expect(scroll.offset, 500);
    });
  }
}
