import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/theme/interface_style_scope.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/features/reader/widgets/page_turn_view.dart';

void main() {
  for (final (enabled, reduceMotion) in [(true, true), (false, false)]) {
    testWidgets('关闭动效后手势松开时瞬切（设置 $enabled，系统 $reduceMotion）', (tester) async {
      final controller = PageController();
      addTearDown(controller.dispose);
      int? page;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: InterfaceStyleScope(
              style: AppInterfaceStyle.liquidGlass,
              child: child!,
            ),
          ),
          home: PageTurnView(
            controller: controller,
            total: 3,
            animate: enabled,
            itemBuilder: (_, index) => Center(child: Text('第 ${index + 1} 页')),
            onPageChanged: (value) => page = value,
          ),
        ),
      );
      final gesture = await tester.startGesture(const Offset(500, 250));
      await gesture.moveBy(const Offset(-50, 0));
      await gesture.moveBy(const Offset(-180, 0));
      await tester.pump();
      expect(controller.page, 0);
      await gesture.up();
      await tester.pump();
      expect(controller.page, 1);
      expect(page, 2);
      expect(
        tester
            .widgetList<ClipRSuperellipse>(find.byType(ClipRSuperellipse))
            .every((clip) => clip.clipBehavior == Clip.none),
        isTrue,
      );
    });
  }
}
