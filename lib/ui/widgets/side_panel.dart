import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'kit.dart';
import 'slide_panel.dart';

/// A form or details at the right of a page: a header, the parts below each
/// other and buttons at the bottom.
class SidePanel extends StatefulWidget {
  const SidePanel({
    super.key,
    required this.title,
    this.subtitle,
    this.tile,
    this.status,
    this.headerActions = const [],
    required this.onClose,
    required this.children,
    this.footer = const [],
    this.scroll = true,
    this.draft,
  });

  final String title;
  final String? subtitle;
  final Widget? tile;
  final Widget? status;
  final List<Widget> headerActions;
  final VoidCallback onClose;
  final List<Widget> children;

  /// Buttons; the last one takes the room that is left.
  final List<Widget> footer;

  /// Off when [children] holds one widget that scrolls on its own.
  final bool scroll;

  /// What was entered, for forms that do not save on their own. A click next
  /// to the panel asks before it throws changes away.
  final List<Object?> Function()? draft;

  @override
  State<SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<SidePanel> {
  late final List<Object?>? _first = widget.draft?.call();
  PanelGuard? _guard;

  @override
  void initState() {
    super.initState();
    _first;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _guard = PanelGuard.maybeOf(context)
      ?..watch(this, () {
        final draft = widget.draft;
        final first = _first;
        return draft != null && first != null && draftChanged(first, draft());
      });
  }

  @override
  void dispose() {
    _guard?.forget(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final SidePanel(
      :title,
      :subtitle,
      :tile,
      :status,
      :headerActions,
      :onClose,
      :children,
      :footer,
      :scroll,
    ) = widget;
    final phone = isPhone(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: phone
              ? null
              : Border(left: BorderSide(color: AppColors.borderStrong)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 17, 14, 13),
                child: Row(
                  children: [
                    if (tile != null) ...[tile, const SizedBox(width: 12)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.35,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (status != null) ...[
                      const SizedBox(width: 8),
                      status,
                      const SizedBox(width: 4),
                    ],
                    ...headerActions,
                    ToolButton(
                      icon: Icons.close,
                      iconSize: 18,
                      tooltip: 'Close',
                      onTap: onClose,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: scroll
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                        children: children,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
              ),
              if (footer.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: AppColors.borderStrong),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        for (final button in footer.take(
                          footer.length - 1,
                        )) ...[button, const SizedBox(width: 8)],
                        Expanded(child: footer.last),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Saving", then "Saved", next to the title of a form that saves on its own.
class SaveStatus extends StatelessWidget {
  const SaveStatus({super.key, required this.saving, required this.saved});

  final bool saving;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    if (!saving && !saved) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (saving)
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(Icons.check, size: 14, color: AppColors.accent),
        const SizedBox(width: 5),
        Text(
          saving ? 'Saving' : 'Saved',
          style: TextStyle(fontSize: 12.5, color: AppColors.accent),
        ),
      ],
    );
  }
}

/// The small red bin at the bottom of an edit form.
class PanelDeleteButton extends StatelessWidget {
  const PanelDeleteButton({
    super.key,
    required this.tooltip,
    required this.onTap,
  });

  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FilledButton(
        style: dangerButtonStyle().copyWith(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          fixedSize: const WidgetStatePropertyAll(Size(38, 36)),
          minimumSize: const WidgetStatePropertyAll(Size(38, 36)),
        ),
        onPressed: onTap,
        child: const Icon(Icons.delete_outline, size: 18),
      ),
    );
  }
}

/// One part of a side panel. Forms for something new give the parts a
/// [number], so it is clear what to fill in first.
class PanelStep extends StatelessWidget {
  const PanelStep({
    super.key,
    this.number,
    this.title,
    this.first = false,
    required this.children,
  });

  final int? number;
  final String? title;
  final bool first;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(top: first ? 4 : 18, bottom: 18),
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(top: BorderSide(color: AppColors.borderStrong)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (number != null) ...[
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$number',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: AppColors.surface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(child: PanelTitle(title!)),
              ],
            ),
            const SizedBox(height: 12),
          ],
          ...children,
        ],
      ),
    );
  }
}

class PanelTitle extends StatelessWidget {
  const PanelTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: AppColors.textPrimary,
      ),
    );
  }
}

/// Fields most people do not need, folded away.
class MoreOptions extends StatefulWidget {
  const MoreOptions({
    super.key,
    required this.summary,
    required this.children,
    this.open = false,
  });

  final String summary;
  final List<Widget> children;
  final bool open;

  @override
  State<MoreOptions> createState() => _MoreOptionsState();
}

class _MoreOptionsState extends State<MoreOptions> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) {
    return PanelStep(
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.transparent,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const PanelTitle('More options'),
                    const SizedBox(height: 2),
                    Text(
                      widget.summary,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedRotation(
                turns: _open ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: Icon(
                  Icons.keyboard_arrow_down,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (_open) ...[const SizedBox(height: 16), ...widget.children],
      ],
    );
  }
}

/// What is wrong with a typed port, or null. Blank is fine.
String? portError(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  final port = int.tryParse(value);
  return port == null || port < 1 || port > 65535
      ? 'Enter a number between 1 and 65535'
      : null;
}

/// Something to type in or pick, with its name above it.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    this.optional = false,
    this.helper,
    required this.child,
  });

  final String label;
  final bool optional;
  final String? helper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            children: [
              if (optional)
                TextSpan(
                  text: ' (optional)',
                  style: TextStyle(
                    fontWeight: FontWeight.w400,
                    color: AppColors.textFaint,
                  ),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        child,
        if (helper != null) ...[
          const SizedBox(height: 5),
          Text(
            helper!,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

/// A text field with its name above it. With [secret] it gets a button that
/// shows what was typed.
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    this.label,
    this.optional = false,
    this.helper,
    this.hint,
    required this.controller,
    this.secret = false,
    this.autofocus = false,
    this.focusNode,
    this.keyboardType,
    this.textInputAction,
    this.minLines,
    this.maxLines = 1,
    this.mono = false,
    this.enabled = true,
    this.readOnly = false,
    this.validator,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
    this.inputFormatters,
    this.autofillHints,
  });

  final String? label;
  final bool optional;
  final String? helper;
  final String? hint;
  final TextEditingController controller;
  final bool secret;
  final bool autofocus;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? minLines;
  final int? maxLines;
  final bool mono;
  final bool enabled;
  final bool readOnly;
  final FormFieldValidator<String>? validator;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final suffix = widget.secret
        ? ToolButton(
            icon: _shown
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            tooltip: _shown ? 'Hide' : 'Show',
            size: 30,
            onTap: () => setState(() => _shown = !_shown),
          )
        : widget.suffix;
    final field = TextFormField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      obscureText: widget.secret && !_shown,
      enabled: widget.enabled,
      readOnly: widget.readOnly,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      minLines: widget.minLines,
      maxLines: widget.secret ? 1 : widget.maxLines,
      validator: widget.validator,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onSubmitted,
      inputFormatters: widget.inputFormatters,
      autofillHints: widget.autofillHints,
      style: TextStyle(
        fontSize: widget.mono ? 12.5 : 13.5,
        height: widget.mono ? 1.45 : null,
        fontFamily: widget.mono ? 'JetBrainsMono' : null,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: widget.hint,
        errorText: widget.errorText,
        suffixIcon: suffix == null
            ? null
            : Padding(padding: const EdgeInsets.only(right: 3), child: suffix),
        suffixIconConstraints: const BoxConstraints(),
      ),
    );
    if (widget.label == null) return field;
    return LabeledField(
      label: widget.label!,
      optional: widget.optional,
      helper: widget.helper,
      child: field,
    );
  }
}

/// Two or three choices as big buttons side by side.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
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
    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: 7),
          Expanded(child: _option(options[i])),
        ],
      ],
    );
  }

  Widget _option((T, String, IconData?) option) {
    final (key, label, icon) = option;
    final selected = key == value;
    final color = selected ? AppColors.textPrimary : AppColors.textSecondary;
    return InkWell(
      onTap: () => onChanged(key),
      borderRadius: BorderRadius.circular(11),
      child: _ChoiceBox(
        selected: selected,
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: selected ? AppColors.accent : color),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceBox extends StatelessWidget {
  const _ChoiceBox({
    required this.selected,
    required this.child,
    required this.padding,
    this.height,
  });

  final bool selected;
  final Widget child;
  final EdgeInsets padding;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: selected ? AppColors.nav : AppColors.field,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: selected ? AppColors.hi : AppColors.edge),
        boxShadow: [
          if (selected) BoxShadow(color: AppColors.hi, spreadRadius: 1),
        ],
      ),
      child: child,
    );
  }
}

/// One of a few ways to do something, each explained in a line of text.
class WayOption extends StatelessWidget {
  const WayOption({
    super.key,
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: _ChoiceBox(
        selected: selected,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.hi : AppColors.edge,
                  width: selected ? 5.5 : 1.5,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    note,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A switch with its name and a line about it. Tapping anywhere flips it.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: BorderRadius.circular(8),
      hoverColor: Colors.transparent,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: mediumWeight,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          AppSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        customBorder: const StadiumBorder(),
        child: Opacity(
          opacity: onChanged == null ? 0.5 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 42,
            height: 25,
            padding: const EdgeInsets.all(3),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: ShapeDecoration(
              color: value ? AppColors.chart : AppColors.buttonLine,
              shape: const StadiumBorder(),
            ),
            child: const SizedBox.square(
              dimension: 19,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A checkbox with its name. Tapping the name works too.
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: BorderRadius.circular(8),
      hoverColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 20,
              child: Checkbox(
                value: value,
                onChanged: onChanged == null
                    ? null
                    : (next) => onChanged!(next ?? false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small explaining text.
class NoteText extends StatelessWidget {
  const NoteText(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.45,
        color: color ?? AppColors.textSecondary,
      ),
    );
  }
}
