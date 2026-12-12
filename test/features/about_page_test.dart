import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/config/app_config.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/icons/app_images.dart';
import 'package:jm_comic/core/theme/app_glass_theme.dart';
import 'package:jm_comic/core/theme/app_theme.dart';
import 'package:jm_comic/core/theme/interface_style_scope.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/sources/app_platform_channel.dart';
import 'package:jm_comic/features/mine/about_page.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class _Channel extends Fake implements AppPlatformChannel {
  final urls = <String>[];
  bool canOpen = true;
  String? version = '1.2.0';

  @override
  Future<String?> versionName() async => version;

  @override
  Future<bool> openUrl(String url) async {
    urls.add(url);
    return canOpen;
  }
}

Widget _host(_Channel channel, AppInterfaceStyle style, Brightness brightness) {
  return ProviderScope(
    overrides: [appPlatformChannelProvider.overrideWithValue(channel)],
    child: LiquidGlassWidgets.wrap(
      theme: AppGlassTheme.preset,
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        theme: brightness == Brightness.light
            ? AppTheme.light(interfaceStyle: style)
            : AppTheme.dark(interfaceStyle: style),
        builder: (_, child) => InterfaceStyleScope(style: style, child: child!),
        home: const AboutPage(),
      ),
    ),
  );
}

void main() {
  for (final style in AppInterfaceStyle.values) {
    for (final brightness in Brightness.values) {
      testWidgets('关于页 $style $brightness 小屏布局、安装版本与外链', (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final channel = _Channel();
        await tester.pumpWidget(_host(channel, style, brightness));
        await tester.pumpAndSettle();
        expect(find.text(AppConfig.appName), findsOneWidget);
        expect(find.text('v1.2.0'), findsOneWidget);
        expect(find.text('© 2026 xzxycx'), findsOneWidget);
        expect(
          tester
              .widgetList<BrandMark>(find.byType(BrandMark))
              .map((m) => m.asset),
          [AppImages.appIcon, AppImages.brandLogo],
        );
        expect(find.text('开源许可'), findsOneWidget);
        expect(find.text('第三方开源许可'), findsOneWidget);
        expect(
          find.textContaining(RegExp('故障|排障|接口|Android|Dart|二维码')),
          findsNothing,
        );
        await tester.tap(find.text('xzxycx'));
        await tester.pump();
        await tester.tap(find.text('GitHub'));
        await tester.pump();
        await tester.ensureVisible(find.text('JM'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('JM'));
        await tester.pump();
        await tester.tap(find.text('Pixiv'));
        await tester.pump();
        expect(channel.urls, [
          'https://space.bilibili.com/1439379986',
          'https://github.com/xzxycx123/JMComic-Flutter-Android',
          'https://18comic.vip/',
          'https://www.pixiv.net/',
        ]);
        await tester.ensureVisible(find.text('开源许可'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('开源许可'));
        await tester.pumpAndSettle();
        expect(find.text('GNU GPL v3.0'), findsOneWidget);
        await tester.tap(find.text('知道了'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('第三方开源许可'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('第三方开源许可'));
        await tester.pumpAndSettle();
        expect(find.byType(LicensePage), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('关于页 $style 版本回退、链接打不开时可复制', (tester) async {
      final channel = _Channel()
        ..canOpen = false
        ..version = null;
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(_host(channel, style, Brightness.light));
      await tester.pumpAndSettle();
      expect(find.text('v${AppConfig.appVersion}'), findsOneWidget);
      await tester.tap(find.text('项目主页'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制链接'));
      await tester.pumpAndSettle();
      expect(copied, AppConfig.projectUrl);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });
  }
}
