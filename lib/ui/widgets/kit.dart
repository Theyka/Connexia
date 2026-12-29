import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../utils/context_menu.dart';
import '../utils/formats.dart';
import 'card_anchor.dart';
import 'app_menu.dart';

export 'app_menu.dart';

/// Below this width the app uses the phone layout.
const double phoneWidth = 760;

bool isPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).width < phoneWidth;

const FontWeight mediumWeight = FontWeight(550);

String plural(int count, String word) => '$count $word${count == 1 ? '' : 's'}';

/// "5 min ago", "Yesterday" and so on.
String timeAgo(DateTime at) {
  final minutes = DateTime.now().difference(at).inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min ago';
  if (minutes < 1440) return '${minutes ~/ 60} h ago';
  final days = minutes ~/ 1440;
  if (days == 1) return 'Yesterday';
  if (days < 31) return '$days days ago';
  return formatDay(at);
}

/// Fields inside get the colour that stays visible on a card or in a dialog.
class OnCard extends StatelessWidget {
  const OnCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(
        context,
      ).copyWith(inputDecorationTheme: fieldTheme(AppColors.fieldOnCard)),
      child: child,
    );
  }
}

/// A pointer that goes down on [child] does not start a selection box.
class NoBand extends StatelessWidget {
  const NoBand({super.key, required this.child});

  final Widget child;

  static final Set<int> _pointers = {};

  static bool owns(int pointer) => _pointers.remove(pointer);

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) => _pointers.add(event.pointer),
      onPointerUp: (event) => _pointers.remove(event.pointer),
      onPointerCancel: (event) => _pointers.remove(event.pointer),
      child: child,
    );
  }
}

/// The frame every page has: a title with its buttons, a row with the search
/// and filters, then the content.
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    this.sub,
    this.subWidget,
    this.actions = const [],
    this.search,
    this.filters,
    required this.slivers,
    this.controller,
    this.anchor,
    this.physics,
    this.bottomPadding = 34,
  });

  final String title;
  final String? sub;
  final Widget? subWidget;
  final List<Widget> actions;
  final Widget? search;
  final Widget? filters;
  final List<Widget> slivers;
  final ScrollController? controller;
  final CardAnchor? anchor;
  final ScrollPhysics? physics;
  final double bottomPadding;

  static EdgeInsets padding(BuildContext context) => isPhone(context)
      ? const EdgeInsets.symmetric(horizontal: 16)
      : const EdgeInsets.symmetric(horizontal: 28);

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final side = padding(context);
    final hasTools = search != null || filters != null;
    final anchor = this.anchor;
    final content = [
      SliverToBoxAdapter(
        child: NoBand(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: side.add(EdgeInsets.only(top: phone ? 20 : 26)),
                child: PageHead(
                  title: title,
                  sub: sub,
                  subWidget: subWidget,
                  actions: actions,
                ),
              ),
              if (hasTools) ...[
                const SizedBox(height: 18),
                if (phone) ...[
                  if (search != null) Padding(padding: side, child: search),
                  if (search != null && filters != null)
                    const SizedBox(height: 10),
                  if (filters != null)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: side,
                      child: filters,
                    ),
                ] else
                  Padding(
                    padding: side,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (search != null) SizedBox(width: 280, child: search),
                        ?filters,
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
      ...slivers,
      SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
    ];
    if (anchor == null) {
      return CustomScrollView(
        controller: controller,
        physics: physics,
        slivers: content,
      );
    }
    return AnchoredScrollView(
      cardAnchor: anchor,
      controller: controller,
      physics: physics,
      slivers: content,
    );
  }
}

class PageHead extends StatelessWidget {
  const PageHead({
    super.key,
    required this.title,
    this.sub,
    this.subWidget,
    this.actions = const [],
  });

  final String title;
  final String? sub;
  final Widget? subWidget;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: isPhone(context) ? 25 : 27,
            height: 1.2,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.95,
            color: AppColors.textPrimary,
          ),
        ),
        if (subWidget != null || sub != null) ...[
          const SizedBox(height: 5),
          subWidget ??
              Text(
                sub!,
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                ),
              ),
        ],
      ],
    );
    if (actions.isEmpty) return titles;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 20,
        runSpacing: 12,
        children: [
          titles,
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// The name of a part of a page, with a small number behind it.
class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    super.key,
    this.count,
    this.trailing,
    this.first = false,
  });

  final String title;
  final Object? count;
  final Widget? trailing;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 24, bottom: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: title,
                  children: [
                    if (count != null)
                      TextSpan(
                        text: '  $count',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textFaint,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.15,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (trailing != null) NoBand(child: trailing!),
          ],
        ),
      ),
    );
  }
}

/// As many equal columns as fit, each at least [minWidth] wide.
class CardGridDelegate extends SliverGridDelegate {
  const CardGridDelegate({
    required this.minWidth,
    required this.height,
    this.gap = 12,
  });

  final double minWidth;
  final double height;
  final double gap;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final columns = math.max(1, ((width + gap) / (minWidth + gap)).floor());
    final cell = (width - gap * (columns - 1)) / columns;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: height + gap,
      crossAxisStride: cell + gap,
      childMainAxisExtent: height,
      childCrossAxisExtent: cell,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(CardGridDelegate old) =>
      old.minWidth != minWidth || old.height != height || old.gap != gap;
}

/// The coloured square with an icon that hosts, groups and pages have.
class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.color,
    this.small = false,
    this.size,
  });

  final IconData icon;
  final Color? color;
  final bool small;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final box = size ?? (small ? 34 : 42);
    final background = color ?? AppColors.box;
    final light =
        (background.r * 299 + background.g * 587 + background.b * 114) / 1000 >
        165 / 255;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(box * 0.31),
      ),
      child: Icon(
        icon,
        size: box * 0.5,
        color: light ? const Color(0xFF12141A) : Colors.white,
      ),
    );
  }
}

enum PillKind { plain, ok, warn, bad, info }

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.kind = PillKind.plain, this.icon});

  final String text;
  final PillKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (background, color) = switch (kind) {
      PillKind.plain => (AppColors.cardHover, AppColors.textSecondary),
      PillKind.ok => (AppColors.successBg, AppColors.success),
      PillKind.warn => (AppColors.warningBg, AppColors.warning),
      PillKind.bad => (AppColors.dangerBg, AppColors.danger),
      PillKind.info => (AppColors.infoBg, AppColors.info),
    };
    return Container(
      height: 23,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: mediumWeight,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Filter buttons in a row; one of them is on.
class FilterChips<T> extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final chips = [
      for (final (option, label) in options)
        ChoicePill(
          label: label,
          selected: option == value,
          onTap: () => onChanged(option),
        ),
    ];
    if (phone) {
      return Row(
        children: [
          for (final chip in chips)
            Padding(padding: const EdgeInsets.only(right: 6), child: chip),
        ],
      );
    }
    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }
}

class ChoicePill extends StatefulWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<ChoicePill> createState() => _ChoicePillState();
}

class _ChoicePillState extends State<ChoicePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        hoverColor: Colors.transparent,
        customBorder: const StadiumBorder(),
        child: Container(
          height: isPhone(context) ? 34 : 30,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: ShapeDecoration(
            color: widget.selected ? AppColors.brand : AppColors.cardHover,
            shape: const StadiumBorder(),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: widget.selected
                    ? AppColors.onBrand
                    : _hovered
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round search field.
class SearchBox extends StatelessWidget {
  const SearchBox({
    super.key,
    required this.controller,
    required this.onChanged,
    this.onSubmitted,
    this.hint = 'Search',
    this.focusNode,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String hint;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(99),
          borderSide: BorderSide(color: color, width: width),
        );
    return SizedBox(
      height: isPhone(context) ? 40 : 36,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          textAlignVertical: TextAlignVertical.center,
          style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            contentPadding: EdgeInsets.fromLTRB(
              0,
              isPhone(context) ? 11 : 9,
              14,
              isPhone(context) ? 11 : 9,
            ),
            prefixIcon: const Padding(
              padding: EdgeInsets.only(left: 13, right: 9),
              child: Icon(Icons.search, size: 17),
            ),
            prefixIconConstraints: const BoxConstraints(),
            suffixIcon: controller.text.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: ToolButton(
                      icon: Icons.close,
                      tooltip: 'Clear',
                      size: 28,
                      onTap: () {
                        controller.clear();
                        onChanged('');
                      },
                    ),
                  ),
            suffixIconConstraints: const BoxConstraints(),
            enabledBorder: border(AppColors.edge),
            focusedBorder: border(AppColors.hi, 1.6),
          ),
        ),
      ),
    );
  }
}

/// A small button with only an icon.
class ToolButton extends StatelessWidget {
  const ToolButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 32,
    this.iconSize = 17,
    this.selected = false,
    this.color,
    this.outlined = false,
  });

  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool selected;
  final Color? color;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: iconSize),
      style: IconButton.styleFrom(
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        foregroundColor: selected ? AppColors.accent : color,
        backgroundColor: selected
            ? AppColors.tint
            : outlined
            ? AppColors.fieldOnCard
            : null,
        side: outlined ? BorderSide(color: AppColors.edge) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.31),
        ),
      ),
    );
  }
}

/// The name of a key, as it is written on the keyboard.
class KeyHint extends StatelessWidget {
  const KeyHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.cardHover,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w500,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

/// Main buttons that delete something.
ButtonStyle dangerButtonStyle() => ButtonStyle(
  backgroundColor: WidgetStatePropertyAll(AppColors.dangerBg),
  foregroundColor: WidgetStatePropertyAll(AppColors.danger),
  side: WidgetStateProperty.resolveWith(
    (states) => BorderSide(
      color: states.contains(WidgetState.hovered)
          ? AppColors.danger
          : AppColors.dangerBg,
    ),
  ),
);

/// 30 px high buttons, for rows and cards.
ButtonStyle smallButtonStyle() => const ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 30)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
  iconSize: WidgetStatePropertyAll(15),
  textStyle: WidgetStatePropertyAll(
    TextStyle(fontFamily: 'Inter', fontSize: 12.5, fontWeight: mediumWeight),
  ),
);

/// A card that can be clicked, picked and opened with a right click.
class HoverCard extends StatefulWidget {
  const HoverCard({
    super.key,
    required this.builder,
    this.selected = false,
    this.radius = 18,
    this.padding = EdgeInsets.zero,
    this.onTap,
    this.onMenu,
    this.onHover,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final bool selected;
  final double radius;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  /// Right click, or a long press on a phone.
  final void Function(Offset globalPosition)? onMenu;
  final ValueChanged<bool>? onHover;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool _hovered = false;

  void _setHovered(bool value) {
    setState(() => _hovered = value);
    widget.onHover?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.radius);
    final onMenu = widget.onMenu;
    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: GestureDetector(
        onLongPressStart: onMenu == null
            ? null
            : (details) => onMenu(details.globalPosition),
        child: InkWell(
          onTap: widget.onTap,
          onSecondaryTapDown: onMenu == null
              ? null
              : (details) => onMenu(details.globalPosition),
          hoverColor: Colors.transparent,
          focusColor: AppColors.hi.withValues(alpha: 0.12),
          borderRadius: radius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: widget.padding,
            decoration: BoxDecoration(
              color: widget.selected ? AppColors.picked : AppColors.card,
              borderRadius: radius,
              border: Border.all(
                color: widget.selected
                    ? AppColors.hi
                    : _hovered
                    ? AppColors.borderStrong
                    : AppColors.border,
              ),
              boxShadow: [
                if (widget.selected)
                  BoxShadow(color: AppColors.hi, spreadRadius: 1)
                else if (_hovered)
                  ...AppColors.cardShadow,
              ],
            ),
            child: widget.builder(context, _hovered),
          ),
        ),
      ),
    );
  }
}

/// A name with a smaller line below.
class CardText extends StatelessWidget {
  const CardText(
    this.title,
    this.sub, {
    super.key,
    this.titleSize = 14,
    this.trailing,
    this.mono = false,
  });

  final String title;
  final String? sub;
  final double titleSize;
  final Widget? trailing;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: titleSize,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.14,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
        if (sub != null && sub!.isNotEmpty)
          Text(
            sub!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: mono ? 12 : 12.5,
              height: 1.45,
              fontFamily: mono ? 'JetBrainsMono' : null,
              color: AppColors.textSecondary,
            ),
          ),
      ],
    );
  }
}

/// A rounded box; [children] are separated by lines.
class ListBox extends StatelessWidget {
  const ListBox({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: AppColors.card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, color: AppColors.border),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A [ListBox] for long lists: rows are built only when they are visible.
class SliverListBox extends StatelessWidget {
  const SliverListBox({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    return DecoratedSliver(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      sliver: SliverList.builder(
        itemCount: itemCount,
        itemBuilder: (context, index) {
          const corner = Radius.circular(18);
          final row = ColoredBox(
            color: AppColors.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (index > 0) Divider(height: 1, color: AppColors.border),
                itemBuilder(context, index),
              ],
            ),
          );
          final last = index == itemCount - 1;
          if (index > 0 && !last) return row;
          return ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? corner : Radius.zero,
              bottom: last ? corner : Radius.zero,
            ),
            child: row,
          );
        },
      ),
    );
  }
}

/// One line of a [ListBox].
class ListRow extends StatefulWidget {
  const ListRow({
    super.key,
    required this.child,
    this.selected = false,
    this.onTap,
    this.onMenu,
    this.onHover,
    this.minHeight = 60,
    this.padding = const EdgeInsets.fromLTRB(16, 9, 12, 9),
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onTap;
  final void Function(Offset globalPosition)? onMenu;
  final ValueChanged<bool>? onHover;
  final double minHeight;
  final EdgeInsets padding;

  @override
  State<ListRow> createState() => _ListRowState();
}

class _ListRowState extends State<ListRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onMenu = widget.onMenu;
    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHover?.call(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onHover?.call(false);
      },
      child: GestureDetector(
        onLongPressStart: onMenu == null
            ? null
            : (details) => onMenu(details.globalPosition),
        child: InkWell(
          onTap: widget.onTap,
          onSecondaryTapDown: onMenu == null
              ? null
              : (details) => onMenu(details.globalPosition),
          hoverColor: Colors.transparent,
          focusColor: AppColors.hi.withValues(alpha: 0.12),
          child: Container(
            constraints: BoxConstraints(minHeight: widget.minHeight),
            padding: widget.padding,
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppColors.picked
                  : _hovered && widget.onTap != null
                  ? AppColors.surfaceAlt
                  : null,
              border: widget.selected
                  ? Border(left: BorderSide(color: AppColors.hi, width: 3))
                  : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// What a page shows while there is nothing on it.
class EmptyPage extends StatelessWidget {
  const EmptyPage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon, size: 56),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.36,
                color: AppColors.textPrimary,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

class NoResults extends StatelessWidget {
  const NoResults([this.text = 'Nothing matches your search', Key? key])
    : super(key: key);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 34, color: AppColors.textFaint),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A coloured box with something the user should know.
class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    super.key,
    this.kind = PillKind.warn,
    this.icon,
    this.trailing,
  });

  final String text;
  final PillKind kind;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final (background, color, defaultIcon) = switch (kind) {
      PillKind.bad => (
        AppColors.dangerBg,
        AppColors.danger,
        Icons.error_outline,
      ),
      PillKind.warn => (
        AppColors.warningBg,
        AppColors.warning,
        Icons.warning_amber_rounded,
      ),
      PillKind.ok => (
        AppColors.successBg,
        AppColors.success,
        Icons.check_circle_outline,
      ),
      PillKind.info => (AppColors.infoBg, AppColors.info, Icons.info_outline),
      PillKind.plain => (
        AppColors.surfaceAlt,
        AppColors.textSecondary,
        Icons.info_outline,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? defaultIcon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              text,
              style: TextStyle(fontSize: 13, height: 1.4, color: color),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// A few choices next to each other in one round bar.
class SegmentBar<T> extends StatelessWidget {
  const SegmentBar({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String, IconData?)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        color: AppColors.textPrimary.withValues(alpha: 0.1),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (option, label, icon) in options)
            InkWell(
              onTap: () => onChanged(option),
              customBorder: const StadiumBorder(),
              hoverColor: Colors.transparent,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: ShapeDecoration(
                  color: option == value ? AppColors.segment : null,
                  shape: const StadiumBorder(),
                  shadows: [
                    if (option == value)
                      const BoxShadow(
                        color: Color(0x29000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                  ],
                ),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: 15,
                        color: option == value
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 7),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: option == value
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A monospace box for commands, keys and fingerprints.
class CodeBox extends StatelessWidget {
  const CodeBox({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.code,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 12.5,
          height: 1.55,
          color: AppColors.textPrimary,
        ),
        child: child,
      ),
    );
  }
}

/// Asks before something is deleted. Returns whether to go on.
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
  String cancel = 'Cancel',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancel),
        ),
        FilledButton(
          style: dangerButtonStyle(),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// A short message at the bottom of the window.
void showMessage(BuildContext context, String text, {int seconds = 2}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: Duration(seconds: seconds),
      ),
    );
}

Future<void> copyText(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showMessage(context, message);
}

/// A small button that shows what is picked and opens a menu to change it.
class MenuButton<T> extends StatelessWidget {
  const MenuButton({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.tooltip,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Builder(
        builder: (context) => OutlinedButton(
          style: smallButtonStyle(),
          onPressed: () async {
            final box = context.findRenderObject()! as RenderBox;
            final picked = await showContextMenuAt<(T,)>(
              context: context,
              globalPosition: box.localToGlobal(
                Offset(box.size.width, box.size.height + 20),
              ),
              items: [
                for (final (option, label) in options)
                  AppMenuItem(
                    value: (option,),
                    icon: option == value ? Icons.check : null,
                    label: label,
                  ),
              ],
            );
            if (picked != null) onChanged(picked.$1);
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                options.where((o) => o.$1 == value).firstOrNull?.$2 ?? tooltip,
              ),
              const SizedBox(width: 4),
              const Icon(Icons.keyboard_arrow_down, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first letter of a name or email address in a coloured square.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 30});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.cardHover,
      borderRadius: BorderRadius.circular(size * 0.33),
    ),
    child: Text(
      name.isEmpty ? '?' : name[0].toUpperCase(),
      style: TextStyle(
        fontSize: size * 0.42,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    ),
  );
}
