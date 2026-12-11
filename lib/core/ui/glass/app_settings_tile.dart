import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../icons/app_icons.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../theme/interface_style_scope.dart';
import 'app_progress_indicator.dart';

class AppSettingsGroup extends StatelessWidget {
  const AppSettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.isLiquidGlass) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return GlassGroupedSection(
      margin: const EdgeInsets.only(bottom: 8),
      shape:
          const LiquidRoundedSuperellipse(borderRadius: AppColors.radiusCard),
      surfaceStyle: GlassSurfaceStyle.solid,
      children: children,
    );
  }
}

class AppSettingsTile extends StatelessWidget {
  const AppSettingsTile({
    super.key,
    this.icon,
    required this.title,
    this.value,
    this.valueMaxLines = 1,
    this.trailing,
    this.onTap,
    this.busy = false,
  });

  final String? icon;
  final String title;
  final String? value;
  final int? valueMaxLines;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool busy;

  static const _insets = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final asset = icon;
    final leading = asset == null
        ? null
        : SizedBox(
            width: 28,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SvgIcon(asset, size: 20, color: scheme.onSurfaceVariant),
            ),
          );
    final label = Text(
      title,
      style: AppTypography.body.copyWith(color: scheme.onSurface),
    );
    final subtitle = value == null || value!.isEmpty
        ? null
        : Text(
            value!,
            style:
                AppTypography.caption.copyWith(color: scheme.onSurfaceVariant),
            maxLines: valueMaxLines,
            overflow: TextOverflow.ellipsis,
          );
    final accessory = busy
        ? const SizedBox.square(
            dimension: 16,
            child: AppProgressIndicator.circular(strokeWidth: 2),
          )
        : trailing == null
            ? null
            : Theme(
                data: Theme.of(context).copyWith(
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  switchTheme: Theme.of(context).switchTheme.copyWith(
                        padding: EdgeInsets.zero,
                      ),
                ),
                child: trailing!,
              );
    final activate = busy ? null : onTap;

    if (context.isLiquidGlass) {
      final tile = GlassListTile(
        contentPadding: _insets,
        leading: leading,
        title: label,
        subtitle: subtitle,
        trailing: accessory ??
            (activate == null
                ? null
                : SvgIcon(AppIcons.forward,
                    size: 16, color: scheme.onSurfaceVariant)),
        onTap: activate,
      );
      return InheritedGlassSurfaceStyle.maybeOf(context) ==
              GlassSurfaceStyle.solid
          ? tile
          : AppSettingsGroup(children: [tile]);
    }
    final radius = BorderRadius.circular(AppColors.radiusCard);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: radius,
        child: InkWell(
          onTap: activate,
          borderRadius: radius,
          child: Padding(
            padding: _insets,
            child: Row(
              children: [
                if (leading != null) ...[leading, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      label,
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        subtitle,
                      ],
                    ],
                  ),
                ),
                if (accessory != null) ...[const SizedBox(width: 8), accessory],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
