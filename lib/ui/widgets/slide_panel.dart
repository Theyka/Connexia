import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'kit.dart';

/// Knows whether the form in a panel holds something that is not saved.
class PanelGuard {
  Object? _owner;
  bool Function()? _unsaved;
  bool _asking = false;

  bool get unsaved => _unsaved?.call() ?? false;

  void watch(Object owner, bool Function() unsaved) {
    _owner = owner;
    _unsaved = unsaved;
  }

  void forget(Object owner) {
    // The next panel may have taken over already.
    if (_owner != owner) return;
    _owner = null;
    _unsaved = null;
  }

  /// Runs [close], after asking when that would lose something.
  Future<void> leave(BuildContext context, VoidCallback close) async {
    if (!unsaved) return close();
    if (_asking) return;
    _asking = true;
    final discard = await confirmDanger(
      context,
      title: 'Discard changes?',
      message: 'What you entered has not been saved.',
      action: 'Discard',
      cancel: 'Keep editing',
    );
    _asking = false;
    if (discard && context.mounted) close();
  }

  static PanelGuard? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GuardScope>()?.guard;
}

class _GuardScope extends InheritedWidget {
  const _GuardScope({required this.guard, required super.child});

  final PanelGuard guard;

  @override
  bool updateShouldNotify(_GuardScope oldWidget) => oldWidget.guard != guard;
}

/// Slides [panel] in from the right edge, and out again once it is null. Fills
/// its parent, but only the panel (and the dimming behind it) takes clicks.
class SlidePanel extends StatefulWidget {
  const SlidePanel({
    super.key,
    required this.panel,
    required this.width,
    this.dim = false,
    this.guard,
    this.onClose,
  });

  final Widget? panel;

  /// On a phone the panel fills the screen instead.
  final double width;

  /// Darkens what is behind; a click there calls [onClose].
  final bool dim;
  final PanelGuard? guard;
  final VoidCallback? onClose;

  @override
  State<SlidePanel> createState() => _SlidePanelState();
}

class _SlidePanelState extends State<SlidePanel>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 150),
    value: widget.panel == null ? 0 : 1,
  )..addStatusListener(_onStatus);
  late final _shown = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final _guard = widget.guard ?? PanelGuard();

  /// Stays until the panel has slid out.
  late Widget? _panel = widget.panel;

  @override
  void initState() {
    super.initState();
    // Its start value depends on the first panel, so not later on demand.
    _controller;
  }

  @override
  void didUpdateWidget(SlidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.panel != null) {
      _panel = widget.panel;
      _controller.forward();
    } else if (_panel != null) {
      _controller.reverse();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && widget.panel == null) {
      setState(() => _panel = null);
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final panel = _panel;
    if (panel == null) return const SizedBox.shrink();
    final phone = isPhone(context);
    final closing = widget.panel == null;
    return Stack(
      children: [
        if (widget.dim && !phone)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: closing,
              child: GestureDetector(
                onTap: () =>
                    _guard.leave(context, () => widget.onClose?.call()),
                child: FadeTransition(
                  opacity: _shown,
                  child: const ColoredBox(color: AppColors.barrier),
                ),
              ),
            ),
          ),
        Positioned(
          key: const ValueKey('panel'),
          top: 0,
          bottom: 0,
          right: 0,
          left: phone ? 0 : null,
          width: phone ? null : widget.width,
          child: IgnorePointer(
            ignoring: closing,
            child: ExcludeFocus(
              excluding: closing,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(1, 0),
                  end: Offset.zero,
                ).animate(_shown),
                child: RepaintBoundary(
                  child: _GuardScope(guard: _guard, child: panel),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows [panel] next to the page, or on top of it when there is no room for
/// both. On a phone it fills the screen. A click on the page closes it.
class PanelHost extends StatefulWidget {
  const PanelHost({
    super.key,
    required this.child,
    required this.panel,
    required this.onClose,
    this.width = 348,
  });

  final Widget child;
  final Widget? panel;
  final VoidCallback onClose;
  final double width;

  @override
  State<PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<PanelHost> {
  final _guard = PanelGuard();

  /// The panel that was open when the mouse went down on the page.
  Widget? _pressedWith;
  Offset _pressedAt = Offset.zero;

  bool _blocks(PointerDownEvent event) =>
      widget.panel != null && _guard.unsaved;

  void _onDown(PointerDownEvent event) {
    _pressedWith = widget.panel;
    _pressedAt = event.position;
  }

  void _onUp(PointerUpEvent event) {
    final open = _pressedWith;
    _pressedWith = null;
    // Scrolling and drawing a selection box are not clicks.
    if (open == null || (event.position - _pressedAt).distance > kTouchSlop) {
      return;
    }
    if (_guard.unsaved) {
      _guard.leave(context, widget.onClose);
      return;
    }
    // The click may open something else in the panel, for example with the
    // edit button of another card. Then there is nothing to close.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final now = widget.panel;
        if (mounted && now != null && Widget.canUpdate(open, now)) {
          widget.onClose();
        }
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    final beside = screen >= 980;
    return Stack(
      children: [
        Positioned.fill(
          right: widget.panel != null && beside ? widget.width : 0,
          child: Listener(
            onPointerDown: _onDown,
            onPointerUp: _onUp,
            child: ClickBlocker(blocks: _blocks, child: widget.child),
          ),
        ),
        Positioned.fill(
          child: SlidePanel(
            panel: widget.panel,
            width: widget.width,
            dim: !beside,
            guard: _guard,
            onClose: widget.onClose,
          ),
        ),
      ],
    );
  }
}

/// Keeps a click away from the buttons in [child] when [blocks] says so.
/// Scrolling and hovering still work.
class ClickBlocker extends StatelessWidget {
  const ClickBlocker({super.key, required this.blocks, required this.child});

  final bool Function(PointerDownEvent event) blocks;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        _BlockRecognizer:
            GestureRecognizerFactoryWithHandlers<_BlockRecognizer>(
              _BlockRecognizer.new,
              (recognizer) => recognizer.blocks = blocks,
            ),
      },
      child: child,
    );
  }
}

class _BlockRecognizer extends EagerGestureRecognizer {
  bool Function(PointerDownEvent event)? blocks;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (blocks?.call(event) ?? false) super.addAllowedPointer(event);
  }
}

/// Compares what a form holds now with what it held at first.
bool draftChanged(List<Object?> first, List<Object?> now) =>
    !listEquals(first, now);
