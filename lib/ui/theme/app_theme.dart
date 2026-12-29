import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_colors.dart';

const _medium = FontWeight(550);

ThemeData buildAppTheme() {
  final brightness = AppColors.palette.brightness;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.brand,
        brightness: brightness,
      ).copyWith(
        primary: AppColors.hi,
        onPrimary: AppColors.isDark ? AppColors.onBrand : Colors.white,
        secondary: AppColors.hi,
        surface: AppColors.surface,
        onSurface: AppColors.textPrimary,
        onSurfaceVariant: AppColors.textSecondary,
        outline: AppColors.edge,
        outlineVariant: AppColors.border,
        error: AppColors.danger,
      );

  final base = ThemeData(
    visualDensity: VisualDensity.standard,
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: AppColors.background,
  );

  final textTheme = base.textTheme
      .apply(
        fontFamily: 'Inter',
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      )
      .copyWith(
        bodyLarge: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13.5,
          letterSpacing: 0,
          color: AppColors.textPrimary,
        ),
        bodyMedium: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13.5,
          letterSpacing: 0,
          color: AppColors.textPrimary,
        ),
        bodySmall: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12.5,
          letterSpacing: 0,
          color: AppColors.textSecondary,
        ),
      );

  final overlay = WidgetStateProperty.all(Colors.transparent);

  return base.copyWith(
    textTheme: textTheme,
    dividerColor: AppColors.border,
    dividerTheme: DividerThemeData(
      color: AppColors.border,
      thickness: 1,
      space: 1,
    ),
    canvasColor: AppColors.surface,
    cardColor: AppColors.card,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: AppColors.textPrimary.withValues(alpha: 0.07),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AppColors.hi,
      selectionColor: AppColors.hi.withValues(alpha: 0.28),
      selectionHandleColor: AppColors.hi,
    ),
    inputDecorationTheme: fieldTheme(AppColors.field),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    listTileTheme: ListTileThemeData(
      textColor: AppColors.textPrimary,
      iconColor: AppColors.textSecondary,
      selectedColor: AppColors.accent,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: AppColors.textPrimary,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 12.5,
        color: AppColors.textSecondary,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.card,
      surfaceTintColor: Colors.transparent,
      elevation: 14,
      shadowColor: const Color(0xCC000000),
      menuPadding: const EdgeInsets.all(6),
      textStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: AppColors.textPrimary,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
      barrierColor: AppColors.barrier,
      elevation: 20,
      shadowColor: const Color(0xCC000000),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 460),
      actionsPadding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.border),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.36,
        color: AppColors.textPrimary,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 13.5,
        height: 1.5,
        color: AppColors.textSecondary,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: AppColors.barrier,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.brand.withValues(alpha: 0.45)
              : states.contains(WidgetState.hovered)
              ? Color.lerp(AppColors.brand, Colors.white, 0.14)
              : AppColors.brand,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.onBrand.withValues(alpha: 0.6)
              : AppColors.onBrand,
        ),
        overlayColor: overlay,
        elevation: const WidgetStatePropertyAll(0),
        iconSize: const WidgetStatePropertyAll(17),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: _medium),
        ),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.button.withValues(alpha: 0.45)
              : AppColors.button,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.textFaint
              : AppColors.textPrimary,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? AppColors.border
                : states.contains(WidgetState.hovered)
                ? AppColors.textPrimary
                : AppColors.buttonLine,
          ),
        ),
        overlayColor: overlay,
        iconSize: const WidgetStatePropertyAll(17),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 15),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: _medium),
        ),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.textFaint
              : AppColors.accent,
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? AppColors.accent.withValues(alpha: 0.12)
              : Colors.transparent,
        ),
        iconSize: const WidgetStatePropertyAll(16),
        minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: _medium),
        ),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? AppColors.textFaint.withValues(alpha: 0.5)
              : states.contains(WidgetState.hovered)
              ? AppColors.textPrimary
              : AppColors.textSecondary,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) &&
                  !states.contains(WidgetState.disabled)
              ? AppColors.hover
              : Colors.transparent,
        ),
        overlayColor: overlay,
        iconSize: const WidgetStatePropertyAll(18),
        minimumSize: const WidgetStatePropertyAll(Size(32, 32)),
        fixedSize: const WidgetStatePropertyAll(Size(32, 32)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.chart
            : AppColors.buttonLine,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      overlayColor: overlay,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.hi
            : AppColors.fieldOnCard,
      ),
      checkColor: WidgetStatePropertyAll(
        AppColors.isDark ? AppColors.onBrand : Colors.white,
      ),
      overlayColor: overlay,
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          width: 1.5,
          color: states.contains(WidgetState.selected)
              ? AppColors.hi
              : states.contains(WidgetState.disabled)
              ? AppColors.border
              : AppColors.edge,
        ),
      ),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.hi
            : AppColors.edge,
      ),
      overlayColor: overlay,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: AppColors.chart,
      inactiveTrackColor: AppColors.track,
      thumbColor: AppColors.chart,
      overlayColor: AppColors.chart.withValues(alpha: 0.15),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: AppColors.hi,
      linearTrackColor: AppColors.track,
    ),
    tooltipTheme: TooltipThemeData(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.bubble,
        borderRadius: BorderRadius.circular(10),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 12.5,
        height: 1.35,
        color: Colors.white,
      ),
      waitDuration: const Duration(milliseconds: 500),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.bubble,
      actionTextColor: AppColors.brand,
      contentTextStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: Colors.white,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.dragged) ||
            states.contains(WidgetState.hovered)) {
          return AppColors.textFaint;
        }
        return AppColors.borderStrong;
      }),
      thickness: const WidgetStatePropertyAll(8),
      crossAxisMargin: 2,
      mainAxisMargin: 4,
      radius: const Radius.circular(8),
    ),
  );
}

/// How anything to type in looks. On a card or in a dialog pass
/// [AppColors.fieldOnCard], so the field stays visible.
InputDecorationTheme fieldTheme(Color fill) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: color, width: width),
        gapPadding: 0,
      );
  final touch =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  return InputDecorationTheme(
    filled: true,
    fillColor: fill,
    hoverColor: Colors.transparent,
    isDense: true,
    contentPadding: EdgeInsets.symmetric(
      horizontal: 12,
      vertical: touch ? 11 : 9,
    ),
    hintStyle: TextStyle(color: AppColors.textFaint, fontSize: 13.5),
    labelStyle: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
    floatingLabelStyle: TextStyle(color: AppColors.textSecondary),
    helperStyle: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
    helperMaxLines: 3,
    errorStyle: TextStyle(color: AppColors.danger, fontSize: 12.5),
    errorMaxLines: 3,
    prefixIconColor: AppColors.textSecondary,
    suffixIconColor: AppColors.textSecondary,
    border: border(AppColors.edge),
    enabledBorder: border(AppColors.edge),
    disabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.hi, 1.6),
    errorBorder: border(AppColors.danger),
    focusedErrorBorder: border(AppColors.danger, 1.6),
  );
}
