import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:jm_comic/app.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/router/app_router.dart';
import 'package:jm_comic/core/theme/app_glass_theme.dart';
import 'package:jm_comic/core/ui/app_toast.dart';
import 'package:jm_comic/core/ui/glass/app_glass.dart'
    show AppSettingsTile, AppSwitch;
import 'package:jm_comic/data/local/download_store.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';
import 'package:jm_comic/data/repositories/home_repository.dart';
import 'package:jm_comic/data/repositories/pixiv_repository.dart';
import 'package:jm_comic/features/mine/settings_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_detail_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_providers.dart';
import 'package:jm_comic/features/pixiv/pixiv_reader_page.dart';
import 'package:jm_comic/features/reader/reader_image_saver.dart';
import 'package:jm_comic/features/reader/reader_providers.dart';
import 'package:jm_comic/features/reader/widgets/page_turn_view.dart';
import 'package:jm_comic/features/reader/widgets/reader_hud.dart';
import 'package:jm_comic/features/reader/widgets/scroll_reader_view.dart';
import 'package:jm_comic/features/shell/glass_nav_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_env.dart';

Uri _image(String id, int page) =>
    Uri.https('i.pximg.net', '/${id}_p$page.jpg');

PixivSearchHit _hit(String id) => PixivSearchHit(
      id: id,
      title: '作品 $id',
      author: '画家',
      tags: const ['原创'],
      thumbnail: Uri.https('i.pximg.net', '/thumb/${id}_p0.jpg'),
    );

class _PixivRepository extends Fake implements PixivRepository {
  final firstSearch = Completer<PixivSearchPage>();
  final searchCalls = <(String, int)>[];
  final rankCalls = <(PixivRankPeriod, int)>[];
  final artworkCalls = <String>[];
  final imageCalls = <Uri>[];
  final png = img.encodePng(img.Image(width: 8, height: 8));
  CancelToken? firstToken;
  bool failNextPage = true;
  bool failSecondImage = true;

  @override
  Future<PixivSearchPage> search(
    String query,
    int page, {
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((query, page));
    if (query == 'old') {
      firstToken = cancelToken;
      return firstSearch.future;
    }
    if (query == 'empty') {
      return const PixivSearchPage(items: [], nextPage: null);
    }
    if (page == 1) {
      return PixivSearchPage(
        items: [for (var id = 11; id <= 22; id++) _hit('$id')],
        nextPage: 2,
      );
    }
    if (failNextPage) {
      failNextPage = false;
      throw PixivFailure.network;
    }
    return PixivSearchPage(items: [_hit('22'), _hit('23')], nextPage: null);
  }

  @override
  Future<PixivSearchPage> ranking(
    PixivRankPeriod period,
    int page, {
    CancelToken? cancelToken,
  }) async {
    rankCalls.add((period, page));
    return PixivSearchPage(
      items: [_hit('${31 + period.index}')],
      nextPage: null,
    );
  }

  @override
  Future<PixivArtwork> loadArtwork(
    String id, {
    CancelToken? cancelToken,
  }) async {
    artworkCalls.add(id);
    final count = id == '42' ? 1 : 6;
    return PixivArtwork(
      title: id == '42' ? '单页作品' : '多页作品',
      author: '画家',
      tags: id == '42' ? const ['原创'] : const [],
      pages: [
        for (var page = 0; page < count; page++)
          PixivArtworkPage(
            image: _image(id, page),
            thumbnail: Uri.https('i.pximg.net', '/thumb/${id}_p$page.jpg'),
            width: 320,
            height: 840,
            original: _image(id, page),
          ),
      ],
    );
  }

  @override
  Future<Uint8List> loadImage(Uri uri, {CancelToken? cancelToken}) async {
    imageCalls.add(uri);
    if (uri == _image('17', 1) && failSecondImage) {
      failSecondImage = false;
      throw PixivFailure.image;
    }
    return png;
  }
}

Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  _PixivRepository repository,
  AppInterfaceStyle style, {
  ReaderImageSaver? saver,
}) async {
  final prefs = await testPreferences();
  final api = FakeJmApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
        jmApiProvider.overrideWithValue(api),
        jmBootstrapProvider.overrideWith((_) async => api),
        homeRepositoryProvider
            .overrideWith((_) async => HomeRepository(api: api)),
        pixivRepositoryProvider.overrideWithValue(repository),
        interfaceStyleProvider.overrideWithValue(style),
        if (saver != null) readerImageSaverProvider.overrideWithValue(saver),
      ],
      child: const JmComicApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(JmComicApp)));
}

Future<void> _submit(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(EditableText), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<void> _centerOn(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: .45);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStores);
  setUp(clearTestBoxes);

  test('切换查询取消旧请求，分页失败后重试并去重', () async {
    final repository = _PixivRepository();
    final container = ProviderContainer(
      overrides: [pixivRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(pixivSearchProvider, (_, __) {});
    addTearDown(subscription.close);
    final controller = container.read(pixivSearchProvider.notifier);

    final old = controller.submit('old');
    await controller.submit('new');
    expect(repository.firstToken?.isCancelled, isTrue);
    repository.firstSearch
        .complete(PixivSearchPage(items: [_hit('90')], nextPage: null));
    await old;
    expect(subscription.read().query, 'new');
    expect(subscription.read().items, hasLength(12));

    await controller.loadMore();
    expect(subscription.read().error, PixivFailure.network);
    expect(subscription.read().items, hasLength(12));
    expect(subscription.read().nextPage, 2);
    await controller.loadMore();
    expect(subscription.read().items.map((item) => item.id), [
      for (var id = 11; id <= 23; id++) '$id',
    ]);
    expect(subscription.read().nextPage, isNull);
    expect(
      repository.searchCalls,
      [('old', 1), ('new', 1), ('new', 2), ('new', 2)],
    );
  });

  testWidgets('打开 Pixiv 加载今日排行，搜索后恢复上次选择的榜单', (tester) async {
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    expect(repository.searchCalls, isEmpty);
    expect(repository.rankCalls, isEmpty);

    container.read(goRouterProvider).go('/pixiv');
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 31'), findsOneWidget);
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
    expect(repository.searchCalls, isEmpty);

    await tester.tap(find.text('今日排行'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(PixivRankPeriod.weekly)));
    await tester.pumpAndSettle();
    expect(find.text('作品 32'), findsOneWidget);
    expect(find.text('作品 31'), findsNothing);
    expect(repository.rankCalls.last, (PixivRankPeriod.weekly, 1));

    await tester.enterText(find.byType(EditableText), 'empty');
    await tester.tap(find.byTooltip('搜索或打开作品'));
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('暂无符合条件的作品'), findsOneWidget);
    expect(repository.searchCalls.last, ('empty', 1));

    await tester.tap(find.text('返回发现'));
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 32'), findsOneWidget);
    expect(repository.rankCalls.last, (PixivRankPeriod.weekly, 1));
    expect(repository.searchCalls, [('empty', 1)]);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );

    await _submit(tester, 'empty');
    await _submit(tester, '海');
    expect(repository.searchCalls.last, ('海', 1));
    await tester.dragFrom(const Offset(6, 250), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 32'), findsOneWidget);
    expect(repository.rankCalls, [
      (PixivRankPeriod.daily, 1),
      (PixivRankPeriod.weekly, 1),
    ]);
  });

  for (final style in AppInterfaceStyle.values) {
    testWidgets('Pixiv 设置覆盖 Dock 并对齐设置开关 (${style.name})', (tester) async {
      final container = await _pumpApp(tester, _PixivRepository(), style);
      container.read(goRouterProvider).go('/pixiv');
      await tester.pumpAndSettle();
      final dock = style == AppInterfaceStyle.liquidGlass
          ? find.byType(LiquidGlassNavBar)
          : find.byType(GlassNavBar);
      await tester.tap(find.byTooltip('Pixiv 线路：自动优选'));
      await tester.pumpAndSettle();

      final settings = find.byType(SettingsPage);
      expect(tester.widget<SettingsPage>(settings).pixivFirst, isTrue);
      expect(dock, findsNothing);
      final list =
          find.descendant(of: settings, matching: find.byType(Scrollable));
      final password = find.text('记住密码（自动登录）');
      await tester.scrollUntilVisible(password, 220, scrollable: list.first);
      await _centerOn(tester, password);
      Finder switchFor(String title) => find.descendant(
            of: find.widgetWithText(AppSettingsTile, title),
            matching: find.byType(AppSwitch),
          );
      final animate = switchFor('翻页动画');
      final remember = switchFor('记住密码（自动登录）');
      expect(tester.getTopRight(remember).dx, tester.getTopRight(animate).dx);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('发现'), findsOneWidget);
      expect(dock, findsOneWidget);
    });

    testWidgets('窄屏和键盘避让，接受作品链接和 ID (${style.name})', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final repository = _PixivRepository();
      final container = await _pumpApp(tester, repository, style);
      container.read(goRouterProvider).go('/pixiv');
      await tester.pumpAndSettle();
      final dock = style == AppInterfaceStyle.liquidGlass
          ? find.byType(LiquidGlassNavBar)
          : find.byType(GlassNavBar);
      expect(dock, findsOneWidget);

      await tester.tap(find.byType(EditableText));
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      expect(dock, findsNothing);
      expect(tester.getRect(find.byTooltip('搜索或打开作品')).bottom, lessThan(300));
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();

      await _submit(tester, 'https://example.test/artworks/42');
      expect(find.text('请输入有效的 Pixiv 作品链接或 ID'), findsOneWidget);
      expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
      expect(repository.searchCalls, isEmpty);
      expect(repository.artworkCalls, isEmpty);
      await _submit(tester, 'empty');
      expect(find.text('暂无符合条件的作品'), findsOneWidget);
      await tester.tap(find.text('返回发现'));
      await tester.pumpAndSettle();

      for (final input in ['https://www.pixiv.net/en/artworks/42', '42']) {
        await _submit(tester, input);
        expect(find.byType(PixivDetailPage), findsOneWidget);
        expect(find.text('单页作品'), findsOneWidget);
        expect(dock.hitTestable(), findsNothing);
        expect(find.text('Pixiv#42'), findsOneWidget);
        expect(find.text('开始阅读'), findsOneWidget);
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.byType(PixivPage), findsOneWidget);
        expect(dock, findsOneWidget);
      }
      expect(repository.artworkCalls, ['42', '42']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('从结果进入连续阅读，单页重试，返回后恢复搜索位置', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(380, 660);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    final router = container.read(goRouterProvider);
    router.go('/pixiv');
    await tester.pumpAndSettle();
    await _submit(tester, '海');
    final searchView = find
        .descendant(
          of: find.byType(PixivPage),
          matching: find.byType(Scrollable),
        )
        .last;
    final searchPosition = tester.state<ScrollableState>(searchView).position;
    searchPosition.jumpTo(410);
    await tester.pumpAndSettle();
    final offset = searchPosition.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(find.text('作品 17'));
    await tester.pumpAndSettle();

    expect(find.text('多页作品'), findsOneWidget);
    expect(find.text('作者：画家'), findsOneWidget);
    expect(find.text('页面预览'), findsOneWidget);
    await tester.tap(find.text('开始阅读'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderHud), findsOneWidget);
    expect(repository.imageCalls, isNot(contains(_image('17', 5))));
    final reader = find.byType(ScrollReaderView);
    final readerScrollable =
        find.descendant(of: reader, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(
      find.byTooltip('重新加载图片'),
      350,
      scrollable: readerScrollable,
    );
    await _centerOn(tester, find.byTooltip('重新加载图片'));
    await tester.tap(find.byTooltip('重新加载图片'));
    await tester.pumpAndSettle();
    expect(
      repository.imageCalls.where((uri) => uri == _image('17', 1)),
      hasLength(2),
    );
    expect(repository.artworkCalls, ['17']);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivPage), findsOneWidget);
    expect(
      tester.state<ScrollableState>(searchView).position,
      same(searchPosition),
    );
    expect(searchPosition.pixels, offset);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, '海');
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
    expect(repository.searchCalls, [('海', 1)]);

    await tester.scrollUntilVisible(
      find.text('加载更多'),
      220,
      scrollable: searchView,
    );
    await _centerOn(tester, find.text('加载更多'));
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text(PixivFailure.network.message), findsOneWidget);
    await _centerOn(tester, find.text('重试'));
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('作品 23'),
      120,
      scrollable: searchView,
    );
    expect(find.text('作品 22'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('榜单菜单和 Premium 筛选留出间距，搜索支持系统返回和交互侧滑', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.liquidGlass);
    final router = container.read(goRouterProvider);
    router.go('/pixiv');
    await tester.pumpAndSettle();

    final rank = find.byType(GlassMenu);
    final trigger = tester.widget<GlassMenu>(rank);
    expect(trigger.menuAlignment, GlassMenuAlignment.topRight);
    expect(trigger.quality, AppGlassTheme.overlayQuality);
    expect(tester.getSize(rank).height, inInclusiveRange(28, 32));
    expect(tester.getCenter(rank).dy, tester.getCenter(find.text('发现')).dy);
    await tester.tap(rank);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey(PixivRankPeriod.weekly))).right,
      lessThanOrEqualTo(tester.getRect(rank).right),
    );
    await tester.tap(find.text('本周排行'));
    await tester.pumpAndSettle();
    expect(repository.rankCalls.last, (PixivRankPeriod.weekly, 1));
    expect(find.text('作品 32'), findsOneWidget);

    final filters = find.byWidgetPredicate(
      (widget) =>
          widget is GlassTabBar && widget.tabs.any((tab) => tab.label == '漫画'),
    );
    final filter = tester.widget<GlassTabBar>(filters);
    expect(filter.quality, GlassQuality.premium);
    expect(filter.backgroundQuality, GlassQuality.premium);
    expect(filter.settings!.lensModel, GlassLensModel.paraxial);
    expect(filter.settings!.blur, greaterThan(0));
    expect(filter.settings!.frost, greaterThan(0));
    expect(filter.indicatorSettings, AppGlassTheme.dockIndicatorLens);
    expect(
      tester.getTopLeft(filters).dy - tester.getBottomLeft(find.text('原创')).dy,
      greaterThan(8),
    );
    expect(find.byTooltip('搜索说明'), findsNothing);
    expect(find.byTooltip('Pixiv 线路：自动优选'), findsOneWidget);

    await tester.tap(find.text('原创'));
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    unawaited(tester.binding.handlePopRoute());
    await tester.pumpAndSettle();
    expect(find.text('作品 32'), findsOneWidget);
    expect(find.text('再滑一次退出'), findsNothing);

    await _submit(tester, 'empty');
    final route = ModalRoute.of(tester.element(find.byType(PixivPage)))!;
    final swipe = await tester.startGesture(const Offset(6, 260));
    await swipe.moveBy(const Offset(30, 0));
    await swipe.moveBy(const Offset(70, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(route.popGestureInProgress, isTrue);
    expect(route.animation!.value, inExclusiveRange(0, 1));
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    await tester.dragFrom(const Offset(6, 260), const Offset(550, 0));
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 32'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭 Pixiv 后隐藏入口并拒绝详情深链', (tester) async {
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    final router = container.read(goRouterProvider);
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).setPixivEnabled(false),
    );
    router.go('/pixiv/artwork/42');
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/');
    expect(find.text('Pixiv'), findsNothing);
    expect(repository.rankCalls, isEmpty);
    expect(repository.artworkCalls, isEmpty);
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).setPixivEnabled(true),
    );
    router.go('/pixiv');
    await tester.pumpAndSettle();
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
  });

  testWidgets('阅读器保存原始字节，结束页回详情可点标签搜索', (tester) async {
    final repository = _PixivRepository();
    final saver = MemoryReaderImageSaver();
    final container = await _pumpApp(
      tester,
      repository,
      AppInterfaceStyle.liquidGlass,
      saver: saver,
    );
    container.read(goRouterProvider).go('/pixiv/artwork/42');
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始阅读'));
    await tester.pumpAndSettle();
    final reader = find.byType(PixivReaderPage);
    expect(reader, findsOneWidget);
    await tester.tap(find.byType(GlassPullDownButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存当页原图'));
    await tester.pumpAndSettle();
    expect(saver.files['Pixiv_42_p0.png'], repository.png);
    expect(find.byType(GlassToast), findsOneWidget);
    AppToast.dismiss();

    final scroll =
        tester.widget<ScrollReaderView>(find.byType(ScrollReaderView));
    scroll.controller.jumpTo(scroll.controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('阅读完毕'), findsOneWidget);
    await tester.tap(find.text('返回详情'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
    await tester.tap(find.text('原创'));
    await tester.pumpAndSettle();
    expect(repository.searchCalls.last, ('原创', 1));
    expect(find.text('搜索结果'), findsOneWidget);
  });

  testWidgets('深色阅读器从指定页打开，HUD 自动隐藏后可重新显示', (tester) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    final repository = _PixivRepository()..failSecondImage = false;
    final container = await _pumpApp(
      tester,
      repository,
      AppInterfaceStyle.liquidGlass,
    );
    container.read(goRouterProvider).go('/pixiv/artwork/17/read?page=3');
    await tester.pumpAndSettle();
    expect(find.text('多页作品 · 第 3/6 页'), findsOneWidget);
    expect(find.text('已读 3/6'), findsOneWidget);
    expect(repository.artworkCalls, ['17']);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('已读 3/6'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byType(ScrollReaderView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('已读 3/6'), findsOneWidget);
  });

  testWidgets('Pixiv 逐页切换、缩放锁定和交互侧滑', (tester) async {
    final container = await _pumpApp(
      tester,
      _PixivRepository()..failSecondImage = false,
      AppInterfaceStyle.liquidGlass,
    );
    final router = container.read(goRouterProvider);
    router.go('/pixiv/artwork/17');
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始阅读'));
    await tester.pumpAndSettle();

    final reader = find.byType(PixivReaderPage);
    final route = ModalRoute.of(tester.element(reader))!;
    final more =
        find.descendant(of: reader, matching: find.byType(GlassPullDownButton));
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('翻页方式'));
    await tester.pumpAndSettle();

    final view = find.byType(PageTurnView);
    final pager = tester.widget<PageTurnView>(view).controller;
    final next = tester.getTopRight(view) + const Offset(-100, 250);
    await tester.tapAt(next);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 110));
    expect(pager.page, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.text('多页作品 · 第 2/6 页'), findsOneWidget);

    await tester.runAsync(
      () =>
          container.read(settingsProvider.notifier).setPageTurnAnimation(false),
    );
    await tester.pump();
    await tester.tapAt(next);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(pager.page, 2);

    final center = tester.getCenter(view);
    Future<void> doubleTap() async {
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(
      tester.widget<PageTurnView>(view).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    await doubleTap();
    expect(tester.widget<PageTurnView>(view).physics, isNull);

    final swipe = await tester.startGesture(const Offset(6, 260));
    await swipe.moveBy(const Offset(25, 0));
    await swipe.moveBy(const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(route.popGestureInProgress, isTrue);
    expect(route.animation!.value, inExclusiveRange(0, 1));
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(reader, findsOneWidget);
    expect(route.animation!.value, 1);

    await tester.dragFrom(const Offset(6, 260), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(reader, findsNothing);
    expect(find.byType(PixivDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
