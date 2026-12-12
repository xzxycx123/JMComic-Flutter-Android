import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/icons/app_icons.dart';
import '../../core/icons/app_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../collect/collect_providers.dart';
import '../update/update_providers.dart';
import 'check_in_providers.dart';
import 'settings_widgets.dart';

class MinePage extends ConsumerWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final jm = ref.watch(settingsProvider.select((s) => s.jmEnabled));
    final version =
        ref.watch(updateCheckProvider.select((s) => s.currentVersion));
    return AppGlassPage(
      showBackground: false,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            Text(
              '我的',
              style: AppTypography.title.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: 16),
            if (jm) const _AccountHeader(),
            const SizedBox(height: 18),
            _Shortcuts(jm: jm),
            const SizedBox(height: 24),
            const PlatformSettingsCards(),
            const SizedBox(height: 20),
            AppSurface(
              kind: AppSurfaceKind.controlGroup,
              borderRadius: BorderRadius.circular(AppColors.radiusPanel),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(AppColors.radiusPanel),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    AppListTile(
                      leading: const SvgIcon(AppIcons.settings, size: 21),
                      title: const Text('全部设置'),
                      trailing: const SvgIcon(AppIcons.forward, size: 16),
                      onTap: () => context.push('/mine/settings'),
                    ),
                    Divider(
                      height: 1,
                      indent: 54,
                      endIndent: 16,
                      color: scheme.outlineVariant,
                    ),
                    AppListTile(
                      leading: const SvgIcon(AppIcons.alert, size: 21),
                      title: const Text('关于应用'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            version.isKnown
                                ? version.display
                                : 'v${AppConfig.appVersion}',
                            style: AppTypography.caption
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 6),
                          const SvgIcon(AppIcons.forward, size: 16),
                        ],
                      ),
                      onTap: () => context.push('/mine/about'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountHeader extends ConsumerWidget {
  const _AccountHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountSessionProvider).valueOrNull;
    final loggedIn = account?.isLoggedIn ?? false;
    final signed = ref.watch(checkInProvider.select((s) => s.todayChecked));
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppColors.radiusPanel);
    final name = loggedIn
        ? (account!.username.isEmpty ? '已登录' : account.username)
        : account?.needsLogin == true
            ? '重新登录'
            : '点击登录';
    final identity = InkWell(
      borderRadius: radius,
      onTap: () => context.push(loggedIn ? '/mine/settings/jm' : '/login'),
      child: Row(
        children: [
          const BrandMark(size: 52, radius: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: AppTypography.sectionTitle
                      .copyWith(color: scheme.onSurface),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                if (loggedIn)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SvgIcon(
                          AppIcons.starFilled,
                          size: 14,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text('${account!.coin}', style: AppTypography.numeric),
                        const SizedBox(width: 4),
                        const Text('JCoin', style: AppTypography.caption),
                      ],
                    ),
                  )
                else
                  Text(
                    '本地模式',
                    style: AppTypography.caption
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final button = AppButton(
      onPressed: () => context.push('/mine/check-in'),
      label: signed ? '今日已签' : '每日签到',
      variant: signed ? AppButtonVariant.secondary : AppButtonVariant.primary,
      cornerRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
    return AppSurface(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primaryContainer, scheme.surfaceContainer],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth <
                  200 + MediaQuery.textScalerOf(context).scale(60)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [identity, const SizedBox(height: 12), button],
                );
              }
              return Row(
                children: [
                  Expanded(child: identity),
                  const SizedBox(width: 10),
                  button,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts({required this.jm});
  final bool jm;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blue = Theme.of(context).brightness == Brightness.dark
        ? AppColors.pixivDark
        : AppColors.pixivLight;
    Widget item(String title, String icon, Color tint, String path) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.push(path),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: SvgIcon(icon, size: 23, color: tint),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style:
                        AppTypography.caption.copyWith(color: scheme.onSurface),
                  ),
                ],
              ),
            ),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (jm) item('我的收藏', AppIcons.star, scheme.primary, '/collect'),
        if (jm) item('下载', AppIcons.download, blue.primary, '/download'),
        item('缓存内容', AppIcons.folder, scheme.secondary, '/mine/cache'),
        item(
          '阅读历史',
          AppIcons.bookOpen,
          scheme.onSurfaceVariant,
          '/read-history',
        ),
      ],
    );
  }
}
