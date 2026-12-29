import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ui/screens/home_screen.dart';
import 'ui/state/nav.dart';
import 'ui/state/providers.dart';
import 'ui/state/ui_prefs.dart';
import 'ui/theme/app_colors.dart';
import 'ui/theme/app_theme.dart';
import 'ui/widgets/command_palette.dart';
import 'ui/widgets/update_dialog.dart';
import 'core/debug_log.dart';
import 'core/shortcuts.dart';
import 'core/update/update_controller.dart';

class ConnexiaApp extends ConsumerStatefulWidget {
  const ConnexiaApp({super.key});

  @override
  ConsumerState<ConnexiaApp> createState() => _ConnexiaAppState();
}

class _ConnexiaAppState extends ConsumerState<ConnexiaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppColors.applyPalette(_wantedPalette());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tunnelManagerProvider).startAllAuto();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      ref.read(sessionManagerProvider).closeAllSessionLogs();
    }
  }

  @override
  void didChangePlatformBrightness() => _applyTheme();

  AppPalette _wantedPalette() {
    final dark = switch (ref.read(uiPrefsProvider).themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        PlatformDispatcher.instance.platformBrightness == Brightness.dark,
    };
    return dark ? AppPalette.dark : AppPalette.light;
  }

  /// Widgets read their colours from [AppColors] while they build. A new theme
  /// therefore builds every widget again, including the constant ones; their
  /// state stays.
  void _applyTheme() {
    final palette = _wantedPalette();
    if (!mounted || palette == AppColors.palette) return;
    AppColors.applyPalette(palette);
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    rebuild(context as Element);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(uiPrefsProvider, (_, _) => _applyTheme());
    return MaterialApp(
      title: 'Connexia',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        // Short messages stay small on a wide window.
        final theme = Theme.of(context);
        final width = MediaQuery.sizeOf(context).width;
        return Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              width: min(460, width - 24),
            ),
          ),
          child: child!,
        );
      },
      home: const _GlobalKeyHandler(child: _UpdateStartup(child: HomeScreen())),
    );
  }
}

/// Runs the automatic update check shortly after launch and, if a new release
/// is available, shows the update dialog.
class _UpdateStartup extends ConsumerStatefulWidget {
  final Widget child;

  const _UpdateStartup({required this.child});

  @override
  ConsumerState<_UpdateStartup> createState() => _UpdateStartupState();
}

class _UpdateStartupState extends ConsumerState<_UpdateStartup> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    await Future.delayed(const Duration(seconds: 5));
    if (!mounted) return;
    final state = await ref
        .read(updateControllerProvider.notifier)
        .check(silent: true);
    if (!mounted) return;
    if (state.phase == UpdatePhase.available) {
      await showUpdateDialog(context, startup: true);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _GlobalKeyHandler extends ConsumerStatefulWidget {
  final Widget child;

  const _GlobalKeyHandler({required this.child});

  @override
  ConsumerState<_GlobalKeyHandler> createState() => _GlobalKeyHandlerState();
}

class _GlobalKeyHandlerState extends ConsumerState<_GlobalKeyHandler> {
  final _node = FocusNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _node,
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: widget.child,
    );
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;

    final custom = ref
        .read(settingsControllerProvider)
        .settings
        .customShortcuts;

    bool binding(String id, bool Function() defaultCheck) {
      final chord = resolveShortcut(custom, id);
      if (chord != null) return chord.matches(hk, event.logicalKey);
      return defaultCheck();
    }

    if (binding(
      'newWindow',
      () =>
          hk.isControlPressed &&
          hk.isShiftPressed &&
          event.logicalKey == LogicalKeyboardKey.keyN,
    )) {
      _spawnNewWindow();
      return KeyEventResult.handled;
    }

    if ((hk.isControlPressed || hk.isMetaPressed) &&
        !hk.isShiftPressed &&
        !hk.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyK) {
      showCommandPalette(ref);
      return KeyEventResult.handled;
    }

    if (binding(
      'editCard',
      () =>
          !hk.isControlPressed &&
          !hk.isAltPressed &&
          !hk.isMetaPressed &&
          !hk.isShiftPressed &&
          event.logicalKey == LogicalKeyboardKey.keyE,
    )) {
      if (_isEditingText()) return KeyEventResult.ignored;
      final target = ref.read(hoveredEditTargetProvider);
      if (target == null) return KeyEventResult.ignored;
      _dispatchEdit(target);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  bool _isEditingText() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return false;
    return focus.context!.widget is EditableText ||
        focus.context!.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _spawnNewWindow() {
    try {
      Process.start(
        Platform.resolvedExecutable,
        const [],
        mode: ProcessStartMode.detached,
      );
    } catch (e) {
      writeDebugLog('new window spawn failed: $e');
    }
  }

  void _dispatchEdit(HoveredEditTarget target) {
    switch (target.kind) {
      case HoveredEditKind.host:
        ref.read(hostEditorRequestProvider.notifier).state = HostEditorRequest(
          hostId: target.id,
        );
        break;
      case HoveredEditKind.group:
        ref.read(groupEditorRequestProvider.notifier).state =
            GroupEditorRequest(groupId: target.id);
        break;
      case HoveredEditKind.key:
        ref.read(keyEditorRequestProvider.notifier).state = target.id;
        break;
      case HoveredEditKind.snippet:
        ref.read(snippetEditorRequestProvider.notifier).state =
            SnippetEditorRequest(snippetId: target.id);
        break;
      case HoveredEditKind.tunnel:
        ref.read(appSectionProvider.notifier).state = AppSection.tunnels;
        ref.read(tunnelEditRequestProvider.notifier).state = target.id;
        break;
    }
  }
}
