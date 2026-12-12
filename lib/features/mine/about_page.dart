import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/config/app_config.dart';
import '../../data/models/app_version.dart';
import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/icons/app_images.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import 'app_license.dart';

final _versionProvider = FutureProvider<String>((ref) async {
  final version = await ref.watch(appPlatformChannelProvider).versionName();
  return AppVersion.tryParse(version ?? AppConfig.appVersion)?.display ??
      AppConfig.appVersion;
});

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final version =
        ref.watch(_versionProvider).valueOrNull ?? AppConfig.appVersion;
    final violet =
        dark ? Colors.deepPurple.shade100 : Colors.deepPurple.shade600;
    final secondary =
        dark ? Colors.blueGrey.shade100 : Colors.blueGrey.shade700;
    final ink = theme.colorScheme.onSurface;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _AboutBackdrop(),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final gap =
                      ((constraints.maxHeight - 560) * .15).clamp(16.0, 48.0);
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          children: [
                            _AboutHeader(version: version, gap: gap),
                            SizedBox(height: gap),
                            _GlassGroup(
                              children: [
                                _AboutRow(
                                  label: '作者',
                                  value: AppConfig.author,
                                  icon: AppIcons.user,
                                  tint: violet,
                                  onTap: () =>
                                      _open(context, ref, AppConfig.authorUrl),
                                ),
                                _AboutRow(
                                  label: '项目主页',
                                  value: 'GitHub',
                                  icon: AppIcons.share,
                                  tint: violet,
                                  onTap: () =>
                                      _open(context, ref, AppConfig.projectUrl),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _GlassGroup(
                              children: [
                                Row(
                                  children: [
                                    _SiteLink(
                                      label: 'JM',
                                      logo: const BrandMark.jm(
                                        size: 24,
                                        radius: 6,
                                      ),
                                      onTap: () =>
                                          _open(context, ref, AppConfig.jmUrl),
                                    ),
                                    SizedBox(
                                      height: 24,
                                      child: VerticalDivider(
                                        width: 1,
                                        color: ink.withValues(alpha: .13),
                                      ),
                                    ),
                                    _SiteLink(
                                      label: 'Pixiv',
                                      logo: const SvgIllustration(
                                        AppIcons.pixiv,
                                        width: 24,
                                        height: 24,
                                      ),
                                      onTap: () => _open(
                                        context,
                                        ref,
                                        AppConfig.pixivUrl,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _GlassGroup(
                              children: [
                                _AboutRow(
                                  label: '开源许可',
                                  value: 'GPL-3.0',
                                  icon: AppIcons.bookOpen,
                                  tint: secondary,
                                  onTap: () => showAppLicense(context),
                                ),
                                _AboutRow(
                                  label: '第三方开源许可',
                                  icon: AppIcons.list,
                                  tint: secondary,
                                  onTap: () => showLicensePage(
                                    context: context,
                                    applicationName: AppConfig.appName,
                                    applicationVersion: version,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: gap),
                            Text(
                              AppConfig.copyright,
                              style: AppTypography.caption.copyWith(
                                color: ink.withValues(alpha: .65),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, String url) async {
    final opened = await ref.read(appPlatformChannelProvider).openUrl(url);
    if (opened || !context.mounted) return;
    final copy = await AppDialog.show<bool>(
      context: context,
      title: '无法打开链接',
      message: '可以复制链接，在浏览器中打开。',
      actions: const [
        AppDialogAction(label: '取消'),
        AppDialogAction(label: '复制链接', primary: true, result: true),
      ],
    );
    if (copy != true || !context.mounted) return;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) AppToast.show(context, '链接已复制');
    } on PlatformException {
      if (context.mounted) AppToast.show(context, '复制失败，请重试');
    }
  }
}

class _AboutHeader extends StatelessWidget {
  const _AboutHeader({required this.version, required this.gap});

  final String version;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final dark = scheme.brightness == Brightness.dark;
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: '返回',
                style: IconButton.styleFrom(
                  backgroundColor:
                      Colors.white.withValues(alpha: dark ? .1 : .52),
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: .24),
                  ),
                ),
                icon: SvgIcon(
                  AppIcons.back,
                  size: 18,
                  color: ink,
                ),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/mine'),
              ),
            ),
            Text(
              '关于',
              style: AppTypography.sectionTitle.copyWith(color: ink),
            ),
          ],
        ),
        SizedBox(height: gap * .65),
        const _BrandIcon(),
        const SizedBox(height: 14),
        Text(
          AppConfig.appName,
          textAlign: TextAlign.center,
          style: AppTypography.displayTitle.copyWith(
            fontSize: 28,
            letterSpacing: -.6,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: ink.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: Colors.white24),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 3,
            ),
            child: Text(
              version.startsWith('v') ? version : 'v$version',
              style: AppTypography.caption.copyWith(
                color: ink.withValues(alpha: .75),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AboutBackdrop extends StatelessWidget {
  const _AboutBackdrop();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final base = dark ? scheme.surface : Colors.white;
    final tint = dark ? Colors.deepPurple.shade300 : Colors.deepPurple.shade200;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -.62),
          radius: 1.05,
          colors: [Color.lerp(base, tint, dark ? .15 : .19)!, base],
        ),
      ),
    );
  }
}

class _BrandIcon extends StatelessWidget {
  const _BrandIcon();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: Colors.white60),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white38, Colors.white10, Colors.white30],
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                offset: Offset(0, 9),
                blurRadius: 22,
              ),
            ],
          ),
          child: const BrandMark(size: 98, radius: 26),
        ),
      );
}

class _GlassGroup extends StatelessWidget {
  const _GlassGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final glass = AppGlassTheme.of(context);
    final scheme = glass.scheme;
    final tint = glass.isDark ? Colors.black : Colors.white;
    const radius = 24.0;
    return GlassContainer.card(
      shape: const LiquidRoundedSuperellipse(borderRadius: radius),
      surfaceStyle: GlassSurfaceStyle.glass,
      settings: glass.control().copyWith(
            glassColor: tint.withValues(alpha: glass.isDark ? .36 : .48),
            thickness: 16,
            blur: 14,
            lightIntensity: .65,
          ),
      padding: EdgeInsets.zero,
      margin: EdgeInsets.zero,
      quality: AppGlassTheme.controlQuality,
      useOwnLayer: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: Colors.white.withValues(alpha: glass.isDark ? .24 : .6),
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              tint.withValues(alpha: glass.isDark ? .32 : .54),
              tint.withValues(alpha: glass.isDark ? .22 : .38),
            ],
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final child in children) ...[
                if (child != children.first)
                  Divider(
                    height: 1,
                    indent: 60,
                    endIndent: 18,
                    color: scheme.onSurface.withValues(alpha: .13),
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SiteLink extends StatelessWidget {
  const _SiteLink({
    required this.label,
    required this.logo,
    required this.onTap,
  });

  final String label;
  final Widget logo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(child: logo),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  label,
                  style: AppTypography.bodyStrong.copyWith(color: ink),
                ),
              ),
              const SizedBox(width: 8),
              SvgIcon(
                AppIcons.forward,
                size: 14,
                color: ink.withValues(alpha: .62),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({
    required this.label,
    this.value,
    required this.icon,
    required this.tint,
    required this.onTap,
  });

  final String label;
  final String? value;
  final String icon;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(11),
              ),
              child: SvgIcon(icon, size: 18, color: tint),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Text(
                label,
                style:
                    AppTypography.bodyStrong.copyWith(fontSize: 15, color: ink),
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              Flexible(
                flex: 4,
                fit: FlexFit.tight,
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  style: AppTypography.body
                      .copyWith(color: ink.withValues(alpha: .83)),
                ),
              ),
            ],
            const SizedBox(width: 8),
            SvgIcon(
              AppIcons.forward,
              size: 15,
              color: ink.withValues(alpha: .62),
            ),
          ],
        ),
      ),
    );
  }
}
