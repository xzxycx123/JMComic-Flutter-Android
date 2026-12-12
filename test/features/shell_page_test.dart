import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/app.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/router/app_router.dart';
import 'package:jm_comic/core/theme/interface_style_scope.dart';
import 'package:jm_comic/core/ui/glass/app_switch.dart';
import 'package:jm_comic/data/local/download_store.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/repositories/home_repository.dart';
import 'package:jm_comic/features/mine/jm_settings_page.dart';
import 'package:jm_comic/features/mine/mine_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_settings_section.dart';
import 'package:jm_comic/features/mine/settings_page.dart';
import 'package:jm_comic/features/shell/glass_nav_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_env.dart';

class _MemorySettingsStore extends Fake implements SettingsStore {
  AppSettings _settings = const AppSettings();

  @override
  AppSettings read() => _settings;

  @override
  Future<void> write(AppSettings settings) async {
    _settings = settings;
  }
}

Future<void> _pumpFrames(WidgetTester tester, {int frames = 8}) async {
  for (var index = 0; index < frames; index++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStores();
  });

  setUp(() async {
    await clearTestBoxes();
  });

  test('Dock 三档：首页 / Pixiv / 我的', () {
    expect(GlassNavBar.items.length, 3);
    expect(
      GlassNavBar.items.map((item) => item.label).toList(),
      <String>['JM Comic', 'Pixiv', '我的'],
    );
  });

  testWidgets('Dock 三档切换 + 「我的」二级菜单进入下载与缓存', (tester) async {
    final prefs = await testPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWith((_) => _MemorySettingsStore()),
          downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
          jmApiProvider.overrideWithValue(FakeJmApi()),
          jmBootstrapProvider.overrideWith((ref) async => FakeJmApi()),
          homeRepositoryProvider.overrideWith(
            (ref) async => HomeRepository(api: FakeJmApi()),
          ),
        ],
        child: const JmComicApp(),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byType(GlassNavBar), findsOneWidget);
    final barRect = tester.getRect(find.byType(GlassNavBar));

    await tester.tapAt(barRect.center);
    await _pumpFrames(tester);
    expect(find.byTooltip('搜索或打开作品'), findsOneWidget);

    // 第三档：我的。
    await tester
        .tapAt(Offset(barRect.left + barRect.width * 0.75, barRect.center.dy));
    await _pumpFrames(tester);
    expect(find.text('点击登录'), findsOneWidget);
    expect(find.text('历史记录'), findsNothing);
    expect(find.text('阅读历史'), findsOneWidget);
    expect(find.text('翻页动画'), findsNothing);
    expect(find.text('Pixiv 设置'), findsOneWidget);
    await tester.tap(find.text('JM 设置'));
    await _pumpFrames(tester);
    expect(find.byType(JmSettingsPage), findsOneWidget);
    expect(find.text('记住密码'), findsOneWidget);
    expect(find.text('启用 Pixiv'), findsNothing);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester);
    final mineList = find.descendant(
      of: find.byType(MinePage),
      matching: find.byType(Scrollable),
    );
    final settings = find.text('全部设置');
    await tester.scrollUntilVisible(settings, 170, scrollable: mineList.first);
    await Scrollable.ensureVisible(tester.element(settings), alignment: .4);
    await _pumpFrames(tester);
    expect(find.text('关于应用'), findsOneWidget);
    expect(find.text('关于 Comic Viewer'), findsNothing);
    await tester.tap(settings);
    await _pumpFrames(tester, frames: 12);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(GlassNavBar), findsNothing);
    expect(find.text('翻页动画'), findsOneWidget);
    expect(find.text('启用 Pixiv'), findsNothing);
    expect(find.text('记住密码'), findsNothing);
    for (final name in ['JM 设置', 'Pixiv 设置']) {
      await tester.tap(find.text(name));
      await _pumpFrames(tester, frames: 12);
      expect(find.text(name == 'JM 设置' ? '记住密码' : '启用 Pixiv'), findsOneWidget);
      await tester.tap(find.byTooltip('返回').hitTestable());
      await _pumpFrames(tester, frames: 12);
      expect(find.byType(SettingsPage), findsOneWidget);
    }
    final settingsList = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('第三方开源许可'),
      300,
      scrollable: settingsList.first,
    );
    await _pumpFrames(tester);
    expect(find.textContaining('排障'), findsNothing);
    await tester.tap(find.text('开源许可'));
    await _pumpFrames(tester);
    expect(find.text('GNU GPL v3.0'), findsOneWidget);
    expect(find.textContaining('GNU GENERAL PUBLIC LICENSE'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await _pumpFrames(tester);
    await tester.tap(find.text('第三方开源许可'));
    await _pumpFrames(tester);
    expect(find.byType(LicensePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _pumpFrames(tester);
    await tester.tap(find.text('关于应用'));
    await _pumpFrames(tester, frames: 12);
    expect(find.text('项目主页'), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester, frames: 12);
    expect(find.byType(SettingsPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester, frames: 12);
    expect(find.byType(GlassNavBar), findsOneWidget);

    final container =
        ProviderScope.containerOf(tester.element(find.byType(JmComicApp)));
    container.read(goRouterProvider).go('/mine/settings?section=pixiv');
    await _pumpFrames(tester, frames: 12);
    expect(find.byType(PixivSettingsPage), findsOneWidget);
    expect(find.byType(GlassNavBar), findsNothing);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester, frames: 12);
    await tester.tap(find.text('缓存内容'));
    await _pumpFrames(tester, frames: 12);
    expect(find.text('暂无缓存内容'), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester, frames: 12);
    container.read(goRouterProvider).go('/history');
    await _pumpFrames(tester);
    expect(find.text('暂无缓存内容'), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable());
    await _pumpFrames(tester, frames: 14);
    expect(find.text('点击登录'), findsOneWidget);
    await tester.tap(find.text('下载').hitTestable());
    await _pumpFrames(tester, frames: 12);
    expect(find.text('加入队列'), findsOneWidget);

    // 回「我的」再切回首页
    expect(await tester.binding.handlePopRoute(), isTrue);
    await _pumpFrames(tester, frames: 12);
    expect(find.byType(MinePage), findsOneWidget);
    expect(find.text('再滑一次退出'), findsNothing);
    await tester
        .tapAt(Offset(barRect.left + barRect.width * 0.25, barRect.center.dy));
    await _pumpFrames(tester, frames: 12);
    expect(find.text('JMComic'), findsWidgets);
  });

  for (final style in AppInterfaceStyle.values) {
    testWidgets('窄屏深色大字号的设置导航与 Pixiv 重新启用 ${style.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = _MemorySettingsStore();
      await store.write(
        AppSettings(
          themeMode: AppThemeMode.dark,
          interfaceStyle: style,
          pixivEnabled: false,
        ),
      );
      final prefs = await testPreferences();
      final api = FakeJmApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsStoreProvider.overrideWithValue(store),
            downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
            jmApiProvider.overrideWithValue(api),
            jmBootstrapProvider.overrideWith((_) async => api),
            homeRepositoryProvider
                .overrideWith((_) async => HomeRepository(api: api)),
          ],
          child: const JmComicApp(),
        ),
      );
      final scope =
          ProviderScope.containerOf(tester.element(find.byType(JmComicApp)));
      final router = scope.read(goRouterProvider);
      router.go('/mine');
      await _pumpFrames(tester, frames: 14);
      expect(find.text('Pixiv 设置'), findsOneWidget);
      await tester.tap(find.text('Pixiv 设置'));
      await _pumpFrames(tester, frames: 14);
      expect(find.text('启用 Pixiv'), findsOneWidget);
      expect(find.text('资料来源'), findsNothing);
      await tester.tap(find.byType(AppSwitch).first);
      await _pumpFrames(tester, frames: 14);
      expect(store.read().pixivEnabled, isTrue);
      expect(find.text('资料来源'), findsOneWidget);
      router.go('/mine/settings/jm');
      await _pumpFrames(tester, frames: 14);
      await tester.tap(find.byType(AppSwitch).first);
      await _pumpFrames(tester, frames: 14);
      expect(store.read().jmEnabled, isFalse);
      expect(find.text('账号管理'), findsNothing);
      await scope.read(settingsProvider.notifier).setPixivEnabled(false);
      router.go('/');
      await _pumpFrames(tester, frames: 14);
      expect(find.byType(MinePage), findsOneWidget);
      expect(find.text('每日签到'), findsNothing);
      await tester.tap(find.text('JM 设置'));
      await _pumpFrames(tester, frames: 14);
      await tester.tap(find.byType(AppSwitch).first);
      await _pumpFrames(tester, frames: 14);
      expect(store.read().jmEnabled, isTrue);
      for (final route in [
        '/mine/settings/jm',
        '/mine/settings',
        '/mine/cache',
      ]) {
        router.go(route);
        await _pumpFrames(tester, frames: 14);
        expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
      }
    });
  }

  testWidgets('下载页没有上一页时，两秒内返回两次才退出', (tester) async {
    final platformCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => platformCalls.add(call),
    );

    final prefs = await testPreferences();
    final api = FakeJmApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWith((_) => _MemorySettingsStore()),
          downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
          jmApiProvider.overrideWithValue(api),
          jmBootstrapProvider.overrideWith((_) async => api),
          homeRepositoryProvider
              .overrideWith((_) async => HomeRepository(api: api)),
        ],
        child: const JmComicApp(),
      ),
    );
    await _pumpFrames(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(JmComicApp)));
    final router = container.read(goRouterProvider);
    router.go('/download');
    await _pumpFrames(tester);

    expect(router.canPop(), isFalse);
    expect(
      platformCalls
          .lastWhere(
            (call) => call.method == 'SystemNavigator.setFrameworkHandlesBack',
          )
          .arguments,
      isTrue,
    );
    final exits =
        platformCalls.where((call) => call.method == 'SystemNavigator.pop');
    final toast = find.text('再滑一次退出');
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    expect(toast, findsOneWidget);
    expect(find.text('加入队列'), findsOneWidget);
    expect(exits, isEmpty);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(toast, findsNothing);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    expect(toast, findsOneWidget);
    expect(exits, isEmpty);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(exits, hasLength(1));
  });

  testWidgets('「我的」可切换 LiquidGlass / Metal，Dock 即时更新', (
    tester,
  ) async {
    final prefs = await testPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWith((_) => _MemorySettingsStore()),
          downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
          jmApiProvider.overrideWithValue(FakeJmApi()),
          jmBootstrapProvider.overrideWith((ref) async => FakeJmApi()),
          homeRepositoryProvider.overrideWith(
            (ref) async => HomeRepository(api: FakeJmApi()),
          ),
        ],
        child: const JmComicApp(),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byType(GlassNavBar), findsOneWidget);
    final metalRect = tester.getRect(find.byType(GlassNavBar));
    await tester.tapAt(
      Offset(metalRect.left + metalRect.width * 0.75, metalRect.center.dy),
    );
    await _pumpFrames(tester);

    Future<void> chooseStyle(AppInterfaceStyle style) async {
      await tester.ensureVisible(find.text('全部设置'));
      await _pumpFrames(tester);
      await tester.tap(find.text('全部设置'));
      await _pumpFrames(tester);
      await tester.tap(find.text('界面材质'));
      await _pumpFrames(tester);
      await tester.tap(find.text(style.label).last);
      await _pumpFrames(tester, frames: 12);
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.tap(find.byTooltip('返回').hitTestable());
      await _pumpFrames(tester, frames: 12);
    }

    await chooseStyle(AppInterfaceStyle.liquidGlass);
    expect(find.byType(LiquidGlassNavBar), findsOneWidget);
    expect(find.byType(GlassTabBar), findsOneWidget);
    expect(find.byType(GlassNavBar), findsNothing);
    await chooseStyle(AppInterfaceStyle.metal);
    expect(find.byType(GlassNavBar), findsOneWidget);
    expect(find.byType(LiquidGlassNavBar), findsNothing);
  });

  testWidgets('二级路由、输入和根弹层同步切换材质', (tester) async {
    final prefs = await testPreferences();
    final api = FakeJmApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWith((_) => _MemorySettingsStore()),
          downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
          jmApiProvider.overrideWithValue(api),
          jmBootstrapProvider.overrideWith((_) async => api),
          homeRepositoryProvider
              .overrideWith((_) async => HomeRepository(api: api)),
        ],
        child: const JmComicApp(),
      ),
    );
    await _pumpFrames(tester);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(JmComicApp)));
    final router = container.read(goRouterProvider);
    final settings = container.read(settingsProvider.notifier);
    unawaited(router.push<void>('/search'));
    await _pumpFrames(tester, frames: 12);
    await tester.enterText(find.byType(EditableText), '输入不会丢失');

    final searchContext = tester.element(find.byType(EditableText));
    AppInterfaceStyle? result;
    final resultFuture = showDialog<AppInterfaceStyle>(
      context: searchContext,
      builder: (context) => AlertDialog(
        content: Text(context.interfaceStyle.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(context.interfaceStyle),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    unawaited(resultFuture.then<void>((value) => result = value));
    await _pumpFrames(tester);
    expect(find.text('metal'), findsOneWidget);
    unawaited(settings.setInterfaceStyle(AppInterfaceStyle.liquidGlass));
    await _pumpFrames(tester);
    expect(find.text('liquidGlass'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await _pumpFrames(tester);
    expect(result, AppInterfaceStyle.liquidGlass);
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.controller.text, '输入不会丢失');
    expect(router.canPop(), isTrue);
  });
}
