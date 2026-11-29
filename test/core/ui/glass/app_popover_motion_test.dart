import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/icons/app_icons.dart';
import 'package:jm_comic/core/ui/glass/app_glass.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

Widget _host(
  Widget child, {
  bool disableAnimations = false,
  AppInterfaceStyle style = AppInterfaceStyle.liquidGlass,
}) =>
    LiquidGlassWidgets.wrap(
      theme: AppGlassTheme.preset,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.5),
            disableAnimations: disableAnimations,
          ),
          child: InterfaceStyleScope(style: style, child: child!),
        ),
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );

void main() {
  for (final reduceMotion in [false, true]) {
    testWidgets('真实设置行展开菜单并保持选中语义（减少动态效果：$reduceMotion）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 380);
      addTearDown(tester.view.reset);

      var selection = 0;
      await tester.pumpWidget(
        _host(
          disableAnimations: reduceMotion,
          StatefulBuilder(
            builder: (context, setState) => AppPopover<int>(
              icon: AppIcons.settings,
              title: 'Pixiv 资料线路',
              value: selection,
              options: const {
                0: '自动优选',
                1: '国内直连镜像',
                2: '国际 - Pixiv 官网',
                3: '国际 - pixiv.pictures',
              },
              onSelected: (value) => setState(() => selection = value),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final menu = find.byType(GlassMenu);
      final settingsRow = find.byType(GlassListTile);
      final anchor = tester.getRect(menu);
      final row = tester.getRect(settingsRow);
      expect(anchor.left, row.left);
      expect(anchor.right, row.right);
      expect(anchor.top, row.top);
      expect(
        tester
            .widget<GlassGroupedSection>(find.byType(GlassGroupedSection))
            .surfaceStyle,
        GlassSurfaceStyle.solid,
      );
      final menuWidget = tester.widget<GlassMenu>(menu);
      expect(menuWidget.triggerBuilder, isNotNull);
      expect(menuWidget.menuAlignment, GlassMenuAlignment.topRight);
      expect(
        menuWidget.morphSpeed,
        reduceMotion ? MorphSpeed.instant : MorphSpeed.normal,
      );
      expect(find.byType(GlassPopover), findsNothing);

      final selectedItem = find.widgetWithText(GlassMenuItem, '自动优选');
      final option = find.widgetWithText(GlassMenuItem, '国际 - Pixiv 官网');
      await tester.tap(find.text('Pixiv 资料线路'));
      await tester.pumpAndSettle();
      expect(tester.getRect(settingsRow), row);
      expect(
        tester.widget<GlassMenuItem>(selectedItem).semanticsSelected,
        isTrue,
      );
      expect(tester.getRect(option).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(option).right, lessThanOrEqualTo(320));
      expect(tester.takeException(), isNull);

      unawaited(tester.binding.handlePopRoute());
      await tester.pumpAndSettle();
      expect(option, findsNothing);
      expect(selection, 0);
      expect(find.text('Pixiv 资料线路'), findsOneWidget);

      await tester.tap(find.text('Pixiv 资料线路'));
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pump();
      expect(selection, 2);
      if (reduceMotion) {
        await tester.pump(const Duration(milliseconds: 200));
        expect(option, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('国际 - Pixiv 官网'), findsOneWidget);
    });
  }

  testWidgets('Metal 从底部选单选择图床', (tester) async {
    String? selection;
    await tester.pumpWidget(
      _host(
        style: AppInterfaceStyle.metal,
        AppPopover<String>(
          icon: AppIcons.photo,
          title: 'Pixiv 图床',
          value: '',
          options: const {'': '自动回退', 'mirror': '测试镜像'},
          onSelected: (value) => selection = value,
        ),
      ),
    );
    await tester.tap(find.text('Pixiv 图床'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(GlassMenu), findsNothing);
    await tester.tap(find.text('测试镜像'));
    await tester.pumpAndSettle();
    expect(selection, 'mirror');
  });
}
