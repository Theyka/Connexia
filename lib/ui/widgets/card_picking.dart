import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/nav.dart';
import '../state/providers.dart';
import '../utils/double_click.dart';
import 'app_menu.dart';
import 'band_selection.dart';
import 'card_anchor.dart';
import 'multi_select_bar.dart';
import 'slide_panel.dart';

/// Picking cards of a page: a click, Ctrl+click for more of them, a box drawn
/// with the mouse, or "Select" in the menu of a card. The bar with [pickActions] shows meanwhile.
mixin CardPicking<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, BandSelection<T> {
  final pageScroll = ScrollController();
  final cardAnchor = CardAnchor();
  final _doubleClick = DoubleClick();
  bool _barScheduled = false;

  Offset _pressedAt = Offset.zero;

  /// The card below the last click since the side panel opened or closed.
  String? _pressed;

  Set<String> _cards = const {};
  bool _panelOpen = false;

  /// The card that was last edited in the side panel.
  String? _edited;

  /// The last click that picked one card, until it could be a double click no
  /// more.
  ({String key, VoidCallback open, Offset at, DateTime time})? _lastPick;

  AppSection get pickSection;
  List<MultiSelectAction> pickActions();

  @override
  void initState() {
    super.initState();
    bandScrollController = pageScroll;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    pageScroll.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        multiSelected.isEmpty) {
      return false;
    }
    // An open menu or dialog closes first.
    if (Navigator.of(context, rootNavigator: true).canPop()) return false;
    clearPicked();
    return true;
  }

  void clearPicked() {
    if (multiSelected.isNotEmpty) setState(multiSelected.clear);
  }

  void togglePicked(String key) => setState(() {
    if (!multiSelected.remove(key)) multiSelected.add(key);
  });

  /// On a computer a click picks the card and a double click runs [open]. On a
  /// phone a tap runs [open], or picks while others are picked.
  void tapCard(String key, VoidCallback open) {
    if (!isDesktop) return multiSelected.isEmpty ? open() : togglePicked(key);
    if (ctrlHeld) return togglePicked(key);
    if (enterHeld || _doubleClick.isSecond(key)) {
      clearPicked();
      open();
      return;
    }
    _lastPick = (key: key, open: open, at: _pressedAt, time: DateTime.now());
    setState(
      () => multiSelected
        ..clear()
        ..add(key),
    );
  }

  /// A click next to a side panel closes it, which moves the cards. The second
  /// click of a double click is then no longer over the card it is meant for.
  bool _isMovedDoubleClick(PointerDownEvent event) {
    final last = _lastPick;
    _lastPick = null;
    _pressedAt = event.position;
    _pressed = bandCardKeys.keys
        .where((key) => isOverCard(key, event.position))
        .firstOrNull;
    if (last == null ||
        event.buttons != kPrimaryButton ||
        DateTime.now().difference(last.time) > DoubleClick.limit ||
        (event.position - last.at).distance > kTouchSlop ||
        isOverCard(last.key, event.position)) {
      return false;
    }
    clearPicked();
    last.open();
    return true;
  }

  /// Has to be called when the page builds, with the cards that exist.
  void syncPicked(Iterable<String> existing) {
    ref.listen(appSectionProvider, (_, next) {
      if (next != pickSection) clearPicked();
    });
    final keys = _cards = existing.toSet();
    multiSelected.removeWhere((key) => !keys.contains(key));
    bandCardKeys.removeWhere((key, _) => !keys.contains(key));
    if (_barScheduled) return;
    _barScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _barScheduled = false;
      if (!mounted || ref.read(appSectionProvider) != pickSection) return;
      final bar = ref.read(selectionBarProvider.notifier);
      if (multiSelected.isNotEmpty) {
        bar.state = SelectionBarData(
          count: multiSelected.length,
          actions: pickActions(),
          onClose: clearPicked,
        );
      } else if (bar.state != null) {
        bar.state = null;
      }
    });
  }

  /// Has to be called when the page builds, after [syncPicked]. A side panel
  /// that opens or closes then leaves the card it is about where it is.
  void anchorCards({required bool panelOpen, String? edited}) {
    final changed = panelOpen != _panelOpen;
    _panelOpen = panelOpen;
    if (edited != null) _edited = edited;
    if (!changed) return;
    final pressed = _pressed;
    _pressed = null;
    final page = bandStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (page == null || !page.hasSize || !pageScroll.hasClients) return;

    final visible = <String, Offset>{};
    for (final MapEntry(:key, :value) in bandCardKeys.entries) {
      final card = value.currentContext?.findRenderObject() as RenderBox?;
      if (card == null || !card.hasSize) continue;
      final at = card.localToGlobal(Offset.zero, ancestor: page);
      if (at.dy + card.size.height > 0 && at.dy < page.size.height) {
        visible[key] = at;
      }
    }
    void hold(String card, double at) =>
        cardAnchor.hold(card, at, before: pageScroll.offset + at);

    for (final card in panelOpen ? [edited] : [pressed, _edited]) {
      if (visible[card] case final at?) return hold(card!, at.dy);
    }
    if (panelOpen && _cards.contains(edited)) {
      return cardAnchor.hold(edited!, page.size.height / 3);
    }
    // At least the page should not jump to other cards.
    if (visible.isEmpty || pageScroll.offset <= 0) return;
    final first = visible.entries.reduce(
      (a, b) => b.value.dy < a.value.dy ? b : a,
    );
    hold(first.key, first.value.dy);
  }

  /// The part of the page where a box can be drawn.
  Widget pickArea(Widget child) => Stack(
    key: bandStackKey,
    children: [
      Positioned.fill(
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: onBandPointerDown,
          onPointerMove: onBandPointerMove,
          onPointerUp: onBandPointerUp,
          onPointerCancel: onBandPointerCancel,
          child: ClickBlocker(blocks: _isMovedDoubleClick, child: child),
        ),
      ),
      bandOverlay(),
    ],
  );

  static const selectMenuItem = AppMenuItem(
    value: 'select',
    icon: Icons.check_box_outlined,
    label: 'Select',
  );
}
