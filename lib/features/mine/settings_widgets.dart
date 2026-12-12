import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons/app_icons.dart';
import '../../core/icons/app_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';

class SettingsFrame extends StatelessWidget {
  const SettingsFrame({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppGlassPage(
        appBar: AppGlassAppBar(
          title: Text(title),
          leading: AppIconButton(
            tooltip: '返回',
            icon: const SvgIcon(AppIcons.back, size: 22),
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/mine'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          children: children,
        ),
      );
}

class PlatformSettingsCards extends StatelessWidget {
  const PlatformSettingsCards({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pixiv = theme.brightness == Brightness.dark
        ? AppColors.pixivDark
        : AppColors.pixivLight;
    Widget card(
      String name,
      String subtitle,
      String path,
      ColorScheme scheme,
      Widget logo,
    ) {
      final radius = BorderRadius.circular(AppColors.radiusPanel);
      return Expanded(
        child: Semantics(
          button: true,
          label: name,
          excludeSemantics: true,
          onTap: () => context.push(path),
          child: AppSurface(
            color: Color.alphaBlend(
              scheme.primaryContainer.withValues(alpha: .62),
              scheme.surface,
            ),
            borderRadius: radius,
            onTap: () => context.push(path),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    logo,
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          name,
                          style: AppTypography.bodyStrong
                              .copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        subtitle,
                        style: AppTypography.caption
                            .copyWith(color: scheme.onPrimaryContainer),
                      ),
                    ),
                    SvgIcon(
                      AppIcons.forward,
                      size: 16,
                      color: scheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        card(
          'JM 设置',
          '漫画与账号',
          '/mine/settings/jm',
          theme.colorScheme,
          const BrandMark.jm(size: 26),
        ),
        const SizedBox(width: 12),
        card(
          'Pixiv 设置',
          '插画与图源',
          '/mine/settings/pixiv',
          pixiv,
          const SvgIllustration(AppIcons.pixiv, width: 26, height: 26),
        ),
      ],
    );
  }
}
