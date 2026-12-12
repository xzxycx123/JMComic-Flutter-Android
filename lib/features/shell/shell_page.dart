import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/interface_style_scope.dart';
import '../../core/ui/glass/app_glass_page.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import '../pixiv/pixiv_providers.dart';
import '../update/update_gate.dart';
import 'glass_nav_bar.dart';

/// StatefulShellRoute 保留各分支栈，底栏按用户设置切换材质。
class ShellPage extends ConsumerStatefulWidget {
  const ShellPage({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends ConsumerState<ShellPage> {
  // The glass shell and Metal Scaffold lay out their bodies differently.
  // Reparent the navigator subtree instead of disposing the branch pages.
  final GlobalKey _bodyKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final jm = ref.watch(settingsProvider.select((s) => s.jmEnabled));
    final pixiv = ref.watch(settingsProvider.select((s) => s.pixivEnabled));
    if (pixiv && navigationShell.currentIndex == 0) {
      ref.watch(pixivRankPreviewProvider(PixivRankPeriod.daily));
    }
    // 启动即检查新版本（开关在设置页，检查结果进 updateCheckProvider）。
    final body = UpdateGate(
      child: KeyedSubtree(key: _bodyKey, child: navigationShell),
    );
    void selectBranch(int index) {
      navigationShell.goBranch(
        index,
        initialLocation: index == navigationShell.currentIndex,
      );
    }

    final hideDock = (!jm && !pixiv) ||
        navigationShell.currentIndex == 1 &&
            MediaQuery.viewInsetsOf(context).bottom > 0;
    final theme = navigationShell.currentIndex == 1
        ? AppTheme.pixiv(Theme.of(context).brightness, context.interfaceStyle)
        : Theme.of(context);

    return Theme(
      data: theme,
      child: context.isLiquidGlass
          ? GlassScaffold(
              extendBody: true,
              backgroundColor: theme.colorScheme.surface,
              background: const AppGlassBackground(),
              statusBarStyle: GlassStatusBarStyle.auto,
              body: body,
              bottomBar: hideDock
                  ? null
                  : LiquidGlassNavBar(
                      currentIndex: navigationShell.currentIndex,
                      showJm: jm,
                      showPixiv: pixiv,
                      onSelect: selectBranch,
                    ),
            )
          : Scaffold(
              extendBody: true,
              body: body,
              bottomNavigationBar: hideDock
                  ? null
                  : GlassNavBar(
                      currentIndex: navigationShell.currentIndex,
                      showJm: jm,
                      showPixiv: pixiv,
                      onSelect: selectBranch,
                    ),
            ),
    );
  }
}
