import 'package:flutter/material.dart';

/// Every colour of one theme. The names match `base.css` of the web dashboard,
/// so the two stay the same when one of them changes.
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.hi,
    required this.ink,
    required this.chart,
    required this.canvas,
    required this.page,
    required this.side,
    required this.card,
    required this.soft,
    required this.raise,
    required this.active,
    required this.field,
    required this.fieldOnCard,
    required this.edge,
    required this.code,
    required this.button,
    required this.buttonLine,
    required this.line,
    required this.lineStrong,
    required this.track,
    required this.glass,
    required this.text,
    required this.textSecondary,
    required this.textFaint,
    required this.nav,
    required this.navLine,
    required this.tint,
    required this.successDot,
    required this.success,
    required this.successBg,
    required this.warningDot,
    required this.warning,
    required this.warningBg,
    required this.dangerDot,
    required this.danger,
    required this.dangerBg,
    required this.infoDot,
    required this.info,
    required this.infoBg,
    required this.bubble,
    required this.segment,
  });

  final Brightness brightness;

  /// Outlines, switches and checkboxes.
  final Color hi;

  /// Green text and icons.
  final Color ink;
  final Color chart;

  /// Behind the sidebar and the top bar.
  final Color canvas;
  final Color page;

  /// Side panels.
  final Color side;
  final Color card;

  /// A light shade on top of a card.
  final Color soft;
  final Color raise;

  /// The open tab.
  final Color active;

  /// Anything to type in, on the page and in side panels.
  final Color field;

  /// On a card the usual field colour would disappear.
  final Color fieldOnCard;

  /// Outline of anything to type in or pick.
  final Color edge;
  final Color code;
  final Color button;
  final Color buttonLine;
  final Color line;
  final Color lineStrong;
  final Color track;
  final Color glass;

  final Color text;
  final Color textSecondary;
  final Color textFaint;

  final Color nav;
  final Color navLine;
  final Color tint;

  /// For states, the "dot" colour is for dots, bars and lines, the plain one
  /// for text and icons, and "bg" goes behind it.
  final Color successDot;
  final Color success;
  final Color successBg;
  final Color warningDot;
  final Color warning;
  final Color warningBg;
  final Color dangerDot;
  final Color danger;
  final Color dangerBg;
  final Color infoDot;
  final Color info;
  final Color infoBg;

  /// Tooltips and short messages, with white text.
  final Color bubble;

  /// The chosen part of a segmented choice.
  final Color segment;

  static const dark = AppPalette(
    brightness: Brightness.dark,
    hi: Color(0xFF3DDC97),
    ink: Color(0xFF3DDC97),
    chart: Color(0xFF1FAE78),
    canvas: Color(0xFF12141A),
    page: Color(0xFF12141A),
    side: Color(0xFF161922),
    card: Color(0xFF1D212C),
    soft: Color(0xFF242936),
    raise: Color(0xFF282D3A),
    active: Color(0xFF1D212C),
    field: Color(0xFF262B38),
    fieldOnCard: Color(0xFF2F3545),
    edge: Color(0xFF7A8296),
    code: Color(0xFF282E3B),
    button: Color(0xFF30364A),
    buttonLine: Color(0xFF7A8296),
    line: Color(0xFF333947),
    lineStrong: Color(0xFF434A5B),
    track: Color(0xFF3A4152),
    glass: Color(0x0DFFFFFF),
    text: Color(0xFFECEEF2),
    textSecondary: Color(0xFFA6ACB8),
    textFaint: Color(0xFF979DAB),
    nav: Color(0xFF1A3831),
    navLine: Color(0xFF215845),
    tint: Color(0xFF19342E),
    successDot: Color(0xFF3DDC97),
    success: Color(0xFF3DDC97),
    successBg: Color(0xFF163527),
    warningDot: Color(0xFFF5B841),
    warning: Color(0xFFF5B841),
    warningBg: Color(0xFF362B18),
    dangerDot: Color(0xFFF0645C),
    danger: Color(0xFFFF8F87),
    dangerBg: Color(0xFF35191C),
    infoDot: Color(0xFF5B9DF7),
    info: Color(0xFF8BB9FA),
    infoBg: Color(0xFF1A2740),
    bubble: Color(0xFF4A5267),
    segment: Color(0xFF4A5267),
  );

  static const light = AppPalette(
    brightness: Brightness.light,
    hi: Color(0xFF0B9A63),
    ink: Color(0xFF08734B),
    chart: Color(0xFF0B9A63),
    canvas: Color(0xFFE9ECF1),
    page: Color(0xFFE8EBF1),
    side: Color(0xFFEFF1F5),
    card: Color(0xFFFFFFFF),
    soft: Color(0xFFF0F2F6),
    raise: Color(0xFFD9DEE7),
    active: Color(0xFFFFFFFF),
    field: Color(0xFFFFFFFF),
    fieldOnCard: Color(0xFFECEFF4),
    edge: Color(0xFF767E8E),
    code: Color(0xFFEDF0F5),
    button: Color(0xFFCFD5E0),
    buttonLine: Color(0xFF7B8393),
    line: Color(0xFFD3D9E3),
    lineStrong: Color(0xFFB9C1CE),
    track: Color(0xFFDADFE8),
    glass: Color(0x99FFFFFF),
    text: Color(0xFF12141A),
    textSecondary: Color(0xFF4B515E),
    textFaint: Color(0xFF525968),
    nav: Color(0xFFCDF6E4),
    navLine: Color(0xFF8BEAC1),
    tint: Color(0xFFD4F7E8),
    successDot: Color(0xFF21B568),
    success: Color(0xFF0C6A39),
    successBg: Color(0xFFD9F3E4),
    warningDot: Color(0xFFDD9310),
    warning: Color(0xFF835000),
    warningBg: Color(0xFFFDEECB),
    dangerDot: Color(0xFFD8433A),
    danger: Color(0xFFA81F15),
    dangerBg: Color(0xFFFDE6E3),
    infoDot: Color(0xFF2F77D8),
    info: Color(0xFF1A5FB4),
    infoBg: Color(0xFFE0EDFD),
    bubble: Color(0xFF1D212C),
    segment: Color(0xFFFFFFFF),
  );
}

/// The colours of the theme in use.
abstract final class AppColors {
  static AppPalette _palette = AppPalette.dark;

  static AppPalette get palette => _palette;

  static bool get isDark => _palette.brightness == Brightness.dark;

  /// Widgets read these colours while they build, so the whole tree has to
  /// build again after this. `ConnexiaApp` takes care of that.
  static void applyPalette(AppPalette palette) => _palette = palette;

  /// Connexia green: main buttons and chosen filters, with [onBrand] on top.
  static const Color brand = Color(0xFF3DDC97);
  static const Color onBrand = Color(0xFF0B1220);

  /// Icon tiles without a colour of their own.
  static const Color box = Color(0xFF0F5F45);
  static const Color star = Color(0xFFE9A820);
  static const Color folder = Color(0xFFDD9D1C);

  /// Behind dialogs and panels that lie on top of the page.
  static const Color barrier = Color(0x80080A0E);

  static Color get background => _palette.page;
  static Color get canvas => _palette.canvas;
  static Color get surface => _palette.side;
  static Color get surfaceAlt => _palette.soft;
  static Color get card => _palette.card;
  static Color get cardHover => _palette.raise;
  static Color get active => _palette.active;
  static Color get field => _palette.field;
  static Color get fieldOnCard => _palette.fieldOnCard;
  static Color get edge => _palette.edge;
  static Color get code => _palette.code;
  static Color get button => _palette.button;
  static Color get buttonLine => _palette.buttonLine;
  static Color get track => _palette.track;
  static Color get glass => _palette.glass;

  static Color get border => _palette.line;
  static Color get borderStrong => _palette.lineStrong;

  static Color get textPrimary => _palette.text;
  static Color get textSecondary => _palette.textSecondary;
  static Color get textFaint => _palette.textFaint;

  static Color get accent => _palette.ink;
  static Color get hi => _palette.hi;
  static Color get chart => _palette.chart;
  static Color get nav => _palette.nav;
  static Color get navLine => _palette.navLine;
  static Color get tint => _palette.tint;

  static Color get success => _palette.success;
  static Color get successDot => _palette.successDot;
  static Color get successBg => _palette.successBg;
  static Color get warning => _palette.warning;
  static Color get warningDot => _palette.warningDot;
  static Color get warningBg => _palette.warningBg;
  static Color get danger => _palette.danger;
  static Color get dangerDot => _palette.dangerDot;
  static Color get dangerBg => _palette.dangerBg;
  static Color get info => _palette.info;
  static Color get infoDot => _palette.infoDot;
  static Color get infoBg => _palette.infoBg;

  static Color get bubble => _palette.bubble;
  static Color get segment => _palette.segment;

  /// A chosen card or row: the card colour with some green in it.
  static Color get picked => Color.lerp(_palette.card, _palette.hi, 0.11)!;

  /// Behind an icon button under the pointer.
  static Color get hover => _palette.text.withValues(alpha: 0.15);

  static List<BoxShadow> get cardShadow => isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x12121419),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
          BoxShadow(
            color: Color(0x24121419),
            blurRadius: 20,
            spreadRadius: -8,
            offset: Offset(0, 8),
          ),
        ];

  static List<BoxShadow> get popShadow => [
    BoxShadow(
      color: isDark ? const Color(0xD9000000) : const Color(0x73121419),
      blurRadius: 60,
      spreadRadius: -14,
      offset: const Offset(0, 24),
    ),
  ];
}

/// Colours offered for hosts and groups, the same as on the web.
const List<Color> hostColorOptions = [
  Color(0xFFEB5522),
  Color(0xFFCE0055),
  Color(0xFF438FED),
  Color(0xFF7A5CF0),
  Color(0xFF17A05A),
  Color(0xFF1296B8),
  Color(0xFFB7791F),
  Color(0xFF5B6478),
];
