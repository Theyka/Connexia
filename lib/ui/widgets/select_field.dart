import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/popover.dart';
import 'side_panel.dart';

class SelectOption<T> {
  const SelectOption(
    this.value,
    this.label, {
    this.subtitle,
    this.icon,
    this.iconColor,
  });

  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
}

/// Lets the user pick one of [options] in a sheet at the bottom of a phone.
Future<SelectOption<T>?> showSelectSheet<T extends Object?>({
  required BuildContext context,
  required List<SelectOption<T>> options,
  T? selected,
  bool searchable = true,
  bool autofocus = true,
}) {
  return showModalBottomSheet<SelectOption<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: AppColors.border),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Flexible(
                  child: _SelectPanel<T>(
                    options: options,
                    selected: selected,
                    searchable: searchable,
                    autofocus: autofocus,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class SelectField<T extends Object?> extends StatefulWidget {
  const SelectField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.label,
    this.helperText,
    this.icon,
    this.searchable,
  });

  final T? value;
  final List<SelectOption<T>> options;
  final ValueChanged<T?> onChanged;
  final String label;
  final String? helperText;
  final IconData? icon;

  final bool? searchable;

  @override
  State<SelectField<T>> createState() => _SelectFieldState<T>();
}

class _SelectFieldState<T extends Object?> extends State<SelectField<T>> {
  bool _hovered = false;
  bool _open = false;
  final _boxKey = GlobalKey();

  bool get _isTouch =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  SelectOption<T>? get _selected {
    for (final option in widget.options) {
      if (option.value == widget.value) return option;
    }
    return null;
  }

  Future<void> _pick() async {
    setState(() => _open = true);
    final searchable = widget.searchable ?? widget.options.length >= 8;
    final SelectOption<T>? picked;
    if (_isTouch) {
      picked = await showSelectSheet(
        context: context,
        options: widget.options,
        selected: widget.value,
        searchable: searchable,
      );
    } else {
      picked = await showPopover(
        context: context,
        anchor: _boxKey.currentContext!,
        builder: (_) => _SelectPanel<T>(
          options: widget.options,
          selected: widget.value,
          searchable: searchable,
        ),
      );
    }
    if (!mounted) return;
    setState(() => _open = false);
    if (picked != null) widget.onChanged(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final fill =
        Theme.of(context).inputDecorationTheme.fillColor ?? AppColors.field;
    final field = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: _pick,
        borderRadius: BorderRadius.circular(11),
        hoverColor: Colors.transparent,
        child: Container(
          key: _boxKey,
          width: double.infinity,
          height: _isTouch ? 42 : 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: _open
                  ? AppColors.hi
                  : _hovered
                  ? AppColors.textSecondary
                  : AppColors.edge,
              width: _open ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  selected?.label ?? 'Choose',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: selected != null
                        ? AppColors.textPrimary
                        : AppColors.textFaint,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.keyboard_arrow_down,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
    return LabeledField(
      label: widget.label,
      helper: widget.helperText,
      child: field,
    );
  }
}

class _SelectPanel<T extends Object?> extends StatefulWidget {
  const _SelectPanel({
    required this.options,
    required this.selected,
    required this.searchable,
    this.autofocus = true,
  });

  final List<SelectOption<T>> options;
  final T? selected;
  final bool searchable;
  final bool autofocus;

  @override
  State<_SelectPanel<T>> createState() => _SelectPanelState<T>();
}

class _SelectPanelState<T extends Object?> extends State<_SelectPanel<T>> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(SelectOption<T> option) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return option.label.toLowerCase().contains(q) ||
        (option.subtitle?.toLowerCase().contains(q) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.options.where(_matches).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.searchable)
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    autofocus: widget.autofocus,
                    onChanged: (v) => setState(() => _query = v),
                    onSubmitted: (_) {
                      if (filtered.isNotEmpty) {
                        Navigator.of(context).pop(filtered.first);
                      }
                    },
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration:
                        const InputDecoration.collapsed(
                          hintText: 'Search',
                        ).copyWith(
                          filled: false,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                  ),
                ),
              ],
            ),
          ),
        Flexible(
          child: filtered.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Nothing matches',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(6),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final option = filtered[index];
                    final selected = option.value == widget.selected;
                    return InkWell(
                      onTap: () => Navigator.of(context).pop(option),
                      borderRadius: BorderRadius.circular(10),
                      hoverColor: AppColors.cardHover,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.tint : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            if (option.icon != null) ...[
                              Icon(
                                option.icon,
                                size: 16,
                                color:
                                    option.iconColor ??
                                    (selected
                                        ? AppColors.accent
                                        : AppColors.textSecondary),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    option.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  if (option.subtitle != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      option.subtitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textFaint,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (selected) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.check,
                                size: 16,
                                color: AppColors.accent,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
