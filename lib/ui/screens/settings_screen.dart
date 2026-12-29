import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/shortcuts.dart';
import '../../core/terminal/themes.dart';
import '../../core/update/app_version.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../state/settings_controller.dart';
import '../state/ui_prefs.dart';
import '../theme/app_colors.dart';
import '../widgets/account_settings_panel.dart';
import '../widgets/database_settings_panel.dart';
import '../widgets/kit.dart';
import '../widgets/logo.dart';
import '../widgets/settings_box.dart';
import '../widgets/side_panel.dart';
import '../widgets/update_dialog.dart';

const _title = 'Settings';
const _sub = 'Changes save on their own';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(settingsPageProvider);
    void open(SettingsPage page) =>
        ref.read(settingsPageProvider.notifier).state = page;

    final content = switch (page) {
      SettingsPage.account => const AccountSettingsPanel(),
      SettingsPage.appearance => const _AppearanceSettings(),
      SettingsPage.terminal => const _TerminalSettings(),
      SettingsPage.shortcuts => const _ShortcutSettings(),
      SettingsPage.data => const DatabaseSettingsPanel(),
      SettingsPage.about => const _About(),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return AppPage(
            key: ValueKey(page),
            title: _title,
            sub: _sub,
            filters: FilterChips(
              options: [
                for (final page in SettingsPage.values) (page, page.label),
              ],
              value: page,
              onChanged: open,
            ),
            slivers: [
              SliverPadding(
                padding: AppPage.padding(context),
                sliver: SliverToBoxAdapter(child: content),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(28, 26, 28, 20),
              child: PageHead(title: _title, sub: _sub),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 28, top: 1),
                    child: SizedBox(
                      width: 180,
                      child: Column(
                        children: [
                          for (final entry in SettingsPage.values)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: _NavItem(
                                page: entry,
                                selected: entry == page,
                                onTap: () => open(entry),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: ValueKey(page),
                      padding: const EdgeInsets.fromLTRB(28, 1, 28, 34),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: content,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.page,
    required this.selected,
    required this.onTap,
  });

  final SettingsPage page;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.card : null,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? AppColors.border : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                widget.page.icon,
                size: 17,
                color: selected ? AppColors.accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 11),
              Text(
                widget.page.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: selected || _hovered
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppearanceSettings extends ConsumerStatefulWidget {
  const _AppearanceSettings();

  @override
  ConsumerState<_AppearanceSettings> createState() =>
      _AppearanceSettingsState();
}

class _AppearanceSettingsState extends ConsumerState<_AppearanceSettings> {
  static const _few = 6;

  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(uiPrefsProvider);
    final controller = ref.watch(settingsControllerProvider);
    final settings = controller.settings;
    final current = terminalThemeByName(settings.terminalTheme);
    final all = terminalThemePresets;
    final few = all.take(_few).toList();
    if (!few.any((preset) => preset.name == current.name)) {
      few[_few - 1] = current;
    }
    final shown = _showAll ? all : few;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsBox(
          children: [
            SettingsRow(
              title: 'Theme',
              note: 'For this device only',
              wide: true,
              trailing: [
                SegmentBar(
                  options: const [
                    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
                    (ThemeMode.system, 'System', Icons.computer_outlined),
                  ],
                  value: prefs.themeMode,
                  onChanged: prefs.setThemeMode,
                ),
              ],
            ),
            if (!isPhone(context))
              SettingsRow(
                title: 'Compact sidebar',
                note: 'Show icons only',
                trailing: [
                  AppSwitch(
                    value: prefs.compact,
                    onChanged: (value) => prefs.setCompact(value),
                  ),
                ],
              ),
          ],
        ),
        SectionHeading(
          'Terminal theme',
          count: _showAll ? all.length : '${shown.length} of ${all.length}',
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: CardGridDelegate(
            minWidth: isPhone(context) ? 150 : 180,
            height: 106,
          ),
          itemCount: shown.length,
          itemBuilder: (context, index) {
            final preset = shown[index];
            return _ThemeCard(
              preset: preset,
              selected: preset.name == current.name,
              onTap: () => controller.update(
                settings.copyWith(terminalTheme: preset.name),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () => setState(() => _showAll = !_showAll),
            child: Text(
              _showAll ? 'Show fewer' : 'Show all ${all.length} themes',
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final TerminalThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = preset.theme;
    TextSpan colored(String text, Color color) => TextSpan(
      text: text,
      style: TextStyle(color: color),
    );
    return HoverCard(
      selected: selected,
      radius: 15,
      onTap: onTap,
      builder: (context, _) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: theme.background,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      colored('you@server', theme.green),
                      const TextSpan(text: ':'),
                      colored('~', theme.blue),
                      const TextSpan(text: r'$ ls'),
                      const TextSpan(text: '\n'),
                      colored('config  ', theme.cyan),
                      colored('logs  ', theme.yellow),
                      colored('app', theme.red),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 12,
                    height: 1.7,
                    color: theme.foreground,
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: AppColors.border),
            Container(
              height: 37,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      preset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: mediumWeight,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check, size: 15, color: AppColors.accent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TerminalSettings extends ConsumerWidget {
  const _TerminalSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(settingsControllerProvider);
    final settings = controller.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsBox(
          children: [
            SettingsRow(
              title: 'Text size',
              note: 'You can also zoom with Ctrl and the mouse wheel',
              wide: true,
              trailing: [
                _Stepper(
                  value: settings.fontSize,
                  min: 8,
                  max: 28,
                  decimals: true,
                  less: settings.fontSize - 1,
                  more: settings.fontSize + 1,
                  onChanged: (value) => controller.update(
                    settings.copyWith(fontSize: value.toDouble()),
                  ),
                ),
              ],
            ),
            SettingsRow(
              title: 'Lines to keep',
              note: 'How far you can scroll back in a session',
              wide: true,
              trailing: [
                _Stepper(
                  value: settings.scrollback,
                  min: 100,
                  max: 100000,
                  less: settings.scrollback ~/ 2,
                  more: settings.scrollback * 2,
                  onChanged: (value) => controller.update(
                    settings.copyWith(scrollback: value.toInt()),
                  ),
                ),
              ],
            ),
            SettingsRow(
              title: 'Connect at the same time',
              note: 'How many hosts start connecting at once. The others wait.',
              wide: true,
              trailing: [
                _Stepper(
                  value: settings.maxConcurrentConnects,
                  min: SettingsController.maxConcurrentConnectsMin,
                  max: SettingsController.maxConcurrentConnectsMax,
                  less: settings.maxConcurrentConnects - 1,
                  more: settings.maxConcurrentConnects + 1,
                  onChanged: (value) => controller.update(
                    settings.copyWith(maxConcurrentConnects: value.toInt()),
                  ),
                ),
              ],
            ),
            SettingsRow(
              title: 'Trust new servers without asking',
              note:
                  'Less safe: you will not notice if someone pretends to be a '
                  'new server',
              trailing: [
                AppSwitch(
                  value: settings.autoAcceptHostKeys,
                  onChanged: (value) => controller.update(
                    settings.copyWith(autoAcceptHostKeys: value),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        const NoteText('The terminal colors are under Appearance.'),
      ],
    );
  }
}

/// A number with buttons for less and more; it can also be typed.
class _Stepper extends StatefulWidget {
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.less,
    required this.more,
    this.decimals = false,
    required this.onChanged,
  });

  final num value;
  final num min;
  final num max;
  final num less;
  final num more;
  final bool decimals;
  final ValueChanged<num> onChanged;

  @override
  State<_Stepper> createState() => _StepperState();
}

class _StepperState extends State<_Stepper> {
  late final _text = TextEditingController(text: _format(widget.value));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Stepper old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _text.text = _format(widget.value);
  }

  static String _format(num value) => value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(1);

  void _set(num value) {
    final next = value.clamp(widget.min, widget.max);
    if (next != widget.value) widget.onChanged(next);
  }

  void _commit() {
    final typed = widget.decimals
        ? double.tryParse(_text.text.trim())
        : int.tryParse(_text.text.trim());
    final next = (typed ?? widget.value).clamp(widget.min, widget.max);
    _text.text = _format(next);
    _set(next);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ToolButton(
          icon: Icons.remove,
          iconSize: 16,
          tooltip: 'Less',
          outlined: true,
          onTap: widget.value > widget.min ? () => _set(widget.less) : null,
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 68,
          height: 32,
          child: TextField(
            controller: _text,
            focusNode: _focus,
            textAlign: TextAlign.center,
            textAlignVertical: TextAlignVertical.center,
            keyboardType: TextInputType.numberWithOptions(
              decimal: widget.decimals,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(widget.decimals ? '[0-9.]' : '[0-9]'),
              ),
            ],
            style: TextStyle(
              fontSize: 13.5,
              color: AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            ),
            onSubmitted: (_) => _commit(),
          ),
        ),
        const SizedBox(width: 4),
        ToolButton(
          icon: Icons.add,
          iconSize: 16,
          tooltip: 'More',
          outlined: true,
          onTap: widget.value < widget.max ? () => _set(widget.more) : null,
        ),
      ],
    );
  }
}

class _ShortcutSettings extends ConsumerWidget {
  const _ShortcutSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final custom = ref
        .watch(settingsControllerProvider)
        .settings
        .customShortcuts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsBox(
          children: [
            const SettingsRow(
              title: 'Search or connect',
              trailing: [KeyHint('Ctrl+K')],
            ),
            for (final shortcut in appShortcuts)
              _row(context, ref, shortcut, custom[shortcut.id] ?? ''),
          ],
        ),
        const SizedBox(height: 12),
        const NoteText('Your shortcuts are shared with your other devices.'),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    AppShortcut shortcut,
    String custom,
  ) {
    return SettingsRow(
      title: shortcut.label,
      note: custom.isEmpty ? null : 'Normally ${shortcut.defaultBinding}',
      trailing: [
        KeyHint(custom.isEmpty ? shortcut.defaultBinding : custom),
        if (custom.isNotEmpty)
          ToolButton(
            icon: Icons.restart_alt,
            tooltip: 'Use the normal keys again',
            onTap: () => _saveShortcut(ref, shortcut, null),
          ),
        OutlinedButton(
          style: smallButtonStyle(),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _RecordShortcut(shortcut: shortcut),
          ),
          child: const Text('Change'),
        ),
      ],
    );
  }
}

/// Without [keys] the shortcut goes back to the normal keys.
void _saveShortcut(WidgetRef ref, AppShortcut shortcut, String? keys) {
  final controller = ref.read(settingsControllerProvider);
  final next = Map.of(controller.settings.customShortcuts);
  if (keys == null) {
    next.remove(shortcut.id);
  } else {
    next[shortcut.id] = keys;
  }
  controller.update(controller.settings.copyWith(customShortcuts: next));
}

class _RecordShortcut extends ConsumerWidget {
  const _RecordShortcut({required this.shortcut});

  final AppShortcut shortcut;

  static final _modifiers = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AlertDialog(
      title: Text(shortcut.label),
      content: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (_modifiers.contains(key)) return KeyEventResult.handled;
          if (key != LogicalKeyboardKey.escape) {
            final reset =
                key == LogicalKeyboardKey.backspace ||
                key == LogicalKeyboardKey.delete;
            _saveShortcut(
              ref,
              shortcut,
              reset
                  ? null
                  : ShortcutChord.fromCurrentState(
                      HardwareKeyboard.instance,
                      key,
                    ).format(),
            );
          }
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        },
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 22,
                ),
                decoration: BoxDecoration(
                  color: AppColors.tint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.hi, width: 1.5),
                ),
                child: Text(
                  'Press the new keys now',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: mediumWeight,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const NoteText(
                'Esc cancels, Backspace goes back to the normal keys.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsBox(
          children: [
            SettingsRow(
              leading: const ConnexiaMark(size: 44),
              title: 'Connexia',
              note: AppVersion.label,
            ),
            const UpdateRow(),
            const Padding(
              padding: EdgeInsets.all(16),
              child: NoteText(
                'An SSH client for Windows, macOS, Linux, iOS, Android and '
                'the browser. Free and open source.',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SettingsBox(
          children: [
            _link(
              const Icon(Icons.language, size: 18),
              'connexia.run',
              'https://connexia.run',
            ),
            _link(
              const FaIcon(FontAwesomeIcons.github, size: 17),
              'Source code on GitHub',
              'https://github.com/Theyka/Connexia',
            ),
          ],
        ),
      ],
    );
  }

  Widget _link(Widget icon, String label, String url) => SettingsRow(
    leading: SizedBox(width: 20, child: Center(child: icon)),
    title: label,
    trailing: [
      Icon(Icons.open_in_new, size: 15, color: AppColors.textSecondary),
    ],
    onTap: () async {
      try {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } catch (_) {}
    },
  );
}
