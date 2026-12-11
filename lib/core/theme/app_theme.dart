import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../data/local/settings_store.dart';
import 'app_colors.dart';
import 'app_typography.dart';

/// 组件主题映射（app_colors 只放颜色 token，这里只做映射，widget 里不写 hex）。
abstract final class AppTheme {
  static ThemeData pixiv(Brightness brightness, AppInterfaceStyle style) {
    final dark = brightness == Brightness.dark;
    final scheme = dark ? AppColors.pixivDark : AppColors.pixivLight;
    return _build(
      scheme: scheme,
      scaffoldBackground: scheme.surface,
      ink: scheme.onSurface,
      inkVariant: scheme.onSurfaceVariant,
      shadowColor: dark ? Colors.transparent : AppColors.lightShadow,
      interfaceStyle: style,
    );
  }

  static ThemeData light({
    AppInterfaceStyle interfaceStyle = AppInterfaceStyle.metal,
  }) {
    const scheme = AppColors.lightScheme;
    return _build(
      scheme: scheme,
      scaffoldBackground: AppColors.lightBg,
      ink: AppColors.lightInk,
      inkVariant: AppColors.lightInkVariant,
      shadowColor: AppColors.lightShadow,
      interfaceStyle: interfaceStyle,
    );
  }

  static ThemeData dark({
    AppInterfaceStyle interfaceStyle = AppInterfaceStyle.metal,
  }) {
    const scheme = AppColors.darkScheme;
    return _build(
      scheme: scheme,
      scaffoldBackground: AppColors.darkBg,
      ink: AppColors.darkInk,
      inkVariant: AppColors.darkInkVariant,
      shadowColor: Colors.transparent,
      interfaceStyle: interfaceStyle,
    );
  }

  static ThemeData _build({
    required ColorScheme scheme,
    required Color scaffoldBackground,
    required Color ink,
    required Color inkVariant,
    required Color shadowColor,
    required AppInterfaceStyle interfaceStyle,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBackground,
      splashFactory: InkSparkle.splashFactory,
    );

    return base.copyWith(
      textTheme: AppTypography.textTheme(ink, inkVariant),
      dividerColor: scheme.outlineVariant,
      shadowColor: shadowColor,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: ink,
        titleTextStyle: AppTypography.title.copyWith(color: ink),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: interfaceStyle == AppInterfaceStyle.liquidGlass
                ? const GlassPageTransitionsBuilder(
                    transitionCornerRadius:
                        GlassDefaults.pageTransitionCornerRadius,
                  )
                : const FadeForwardsPageTransitionsBuilder(),
        },
      ),
      // Metal 皮肤的「二级菜单」（`showModalBottomSheet`：阅读器更多、排序、主题
      // 选择等）默认走 M3 的圆形圆角 RRect，和 LiquidGlass 一侧的超椭圆对不上。
      // 统一换成连续曲率（squircle）的顶部圆角，两套皮肤的面板曲率一致。
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppColors.radiusPanel),
          ),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.onSurfaceVariant.withValues(alpha: 0.28),
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHigh,
        circularTrackColor: scheme.surfaceContainerHigh,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        hintStyle: AppTypography.body.copyWith(color: scheme.onSurfaceVariant),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusPill),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusPill),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusPill),
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.6)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle:
            AppTypography.body.copyWith(color: scheme.onInverseSurface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: AppTypography.body.copyWith(color: scheme.onSurface),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: AppTypography.bodyStrong,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          textStyle: AppTypography.bodyStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
          ),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
          textStyle: AppTypography.bodyStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
          ),
          minimumSize: const Size(0, 48),
        ),
      ),
    );
  }
}
