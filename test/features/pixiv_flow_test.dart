import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:jm_comic/app.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/router/app_router.dart';
import 'package:jm_comic/core/theme/app_colors.dart';
import 'package:jm_comic/core/ui/app_toast.dart';
import 'package:jm_comic/core/ui/glass/app_glass.dart'
    show AppSettingsTile, AppSwitch;
import 'package:jm_comic/data/local/download_store.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/local/progress_store.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';
import 'package:jm_comic/data/repositories/home_repository.dart';
import 'package:jm_comic/data/repositories/pixiv_repository.dart';
import 'package:jm_comic/features/pixiv/pixiv_settings_section.dart';
import 'package:jm_comic/features/pixiv/pixiv_detail_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_image.dart';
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

PixivSearchHit _hit(
  String id, {
  PixivContentLevel rating = PixivContentLevel.allAges,
}) =>
    PixivSearchHit(
      id: id,
      rating: rating,
      title: '作品 $id',
      author: '画家',
      tags: const ['原创'],
      thumbnail: Uri.https('i.pximg.net', '/thumb/${id}_p0.jpg'),
    );

class _PixivRepository extends Fake implements PixivRepository {
  _PixivRepository({this.pageSizes = const {}});

  final Map<int, (int, int)> pageSizes;
  final firstSearch = Completer<PixivSearchPage>();
  final searchCalls = <(String, int)>[];
  final searchRatings = <PixivContentLevel?>[];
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
    PixivContentLevel? rating,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((query, page));
    searchRatings.add(rating);
    if (query == '分级样本') {
      return PixivSearchPage(
        items: [
          for (final level in PixivContentLevel.values)
            if (rating == null || rating == level)
              _hit('${page * 100 + level.index}', rating: level),
        ],
        nextPage: page == 1 ? 2 : null,
      );
    }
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
      items: [_hit('${31 + period.index}', rating: period.rating)],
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
      rating: id == '38' ? PixivContentLevel.r18g : PixivContentLevel.allAges,
      title: id == '42' ? '单页作品' : '多页作品',
      author: '画家',
      tags: id == '42' || id == '31' ? const ['原创'] : const [],
      pages: [
        for (var page = 0; page < count; page++)
          PixivArtworkPage(
            image: _image(id, page),
            thumbnail: Uri.https('i.pximg.net', '/thumb/${id}_p$page.jpg'),
            width: pageSizes[page]?.$1 ?? 320,
            height: pageSizes[page]?.$2 ?? 840,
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

class _Progress extends Fake implements ProgressStore {
  final pages = <String, ReaderProgress>{};
  @override
  Future<void> write(
    String albumId,
    String chapterId,
    ReaderProgress progress,
  ) async {
    pages[ProgressStore.keyFor(albumId, chapterId)] = progress;
  }
}

class _ViewerSettingsStore extends Fake implements SettingsStore {
  AppSettings settings = const AppSettings();

  @override
  AppSettings read() => settings;

  @override
  Future<void> write(AppSettings next) async {
    settings = next;
  }
}

Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  _PixivRepository repository,
  AppInterfaceStyle style, {
  ReaderImageSaver? saver,
  SettingsStore? settings,
}) async {
  final prefs = await testPreferences();
  final api = FakeJmApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (settings != null) settingsStoreProvider.overrideWithValue(settings),
        downloadHistoryProvider.overrideWithValue(MemoryDownloadHistory()),
        jmApiProvider.overrideWithValue(api),
        jmBootstrapProvider.overrideWith((_) async => api),
        homeRepositoryProvider
            .overrideWith((_) async => HomeRepository(api: api)),
        pixivRepositoryProvider.overrideWithValue(repository),
        progressStoreProvider.overrideWithValue(_Progress()),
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

Future<Finder> _showDetailImage(WidgetTester tester, int pageNumber) async {
  final detail = find.byType(PixivDetailPage);
  final image = find.descendant(
    of: detail,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is PixivImage && widget.semanticLabel == '第 $pageNumber 页',
    ),
  );
  final scrollable = find.descendant(
    of: detail,
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(image, 240, scrollable: scrollable);
  await _centerOn(tester, image);
  return image;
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

  testWidgets('Material 长按作品时抽屉覆盖 Dock，末项可点', (tester) async {
    final container =
        await _pumpApp(tester, _PixivRepository(), AppInterfaceStyle.metal);
    container.read(goRouterProvider).go('/pixiv');
    await tester.pumpAndSettle();

    final dock = find.byType(GlassNavBar).hitTestable();
    expect(dock, findsOneWidget);
    await tester.longPress(find.byType(PixivImage).first);
    await tester.pumpAndSettle();

    expect(find.text('保存首图').hitTestable(), findsOneWidget);
    expect(dock, findsNothing);
    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
  });

  testWidgets('打开 Pixiv 加载今日排行，搜索后恢复上次选择的榜单', (tester) async {
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    expect(repository.searchCalls, isEmpty);
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);

    container.read(goRouterProvider).go('/pixiv');
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 31'), findsOneWidget);
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
    expect(repository.searchCalls, isEmpty);

    await tester.tap(find.text('今日排行'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassNavBar), findsOneWidget);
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
    testWidgets('搜索按分级筛选，翻页保持条件，降级清除选择（${style.name}）', (tester) async {
      final repository = _PixivRepository();
      final container = await _pumpApp(
        tester,
        repository,
        style,
        settings: _ViewerSettingsStore(),
      );
      final settings = container.read(settingsProvider.notifier);
      await settings.setPixivContent(PixivContentLevel.r18g);
      container.read(goRouterProvider).go(PixivPage.searchLocation('分级样本'));
      await tester.pumpAndSettle();
      Finder chip(PixivContentLevel? level) =>
          find.byKey(ValueKey<PixivContentLevel?>(level));
      expect(chip(PixivContentLevel.r18g), findsOneWidget);
      await tester.tap(chip(PixivContentLevel.r18));
      await tester.pumpAndSettle();
      expect(find.text('作品 100'), findsNothing);
      expect(find.text('作品 101'), findsOneWidget);
      expect(find.text('作品 102'), findsNothing);
      await _centerOn(tester, find.text('加载更多'));
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(repository.searchRatings.last, PixivContentLevel.r18);
      expect(find.text('作品 201'), findsOneWidget);
      await settings.setPixivContent(PixivContentLevel.allAges);
      await tester.pumpAndSettle();
      expect(chip(PixivContentLevel.r18), findsNothing);
      expect(repository.searchRatings.last, isNull);
    });

    testWidgets('分级标签按已同步的等级展示，关闭时清除旧榜单（${style.name}）', (tester) async {
      final repository = _PixivRepository();
      final container = await _pumpApp(
        tester,
        repository,
        style,
        settings: _ViewerSettingsStore(),
      );
      final router = container.read(goRouterProvider);
      final notifier = container.read(settingsProvider.notifier);
      router.go('/pixiv');
      await tester.pumpAndSettle();
      expect(find.text('R18'), findsNothing);
      await notifier.setPixivContent(PixivContentLevel.r18);
      await tester.pumpAndSettle();
      expect(find.text('R18G'), findsNothing);
      expect(
        repository.rankCalls,
        isNot(contains((PixivRankPeriod.weeklyR18g, 1))),
      );
      expect(repository.rankCalls, contains((PixivRankPeriod.dailyR18, 1)));
      final dailyCalls = repository.rankCalls
          .where((call) => call == (PixivRankPeriod.dailyR18, 1));
      final countBeforeTap = dailyCalls.length;
      await tester.tap(find.text('R18'));
      await tester.pumpAndSettle();
      expect(dailyCalls, hasLength(countBeforeTap));
      expect(repository.rankCalls, contains((PixivRankPeriod.weeklyR18, 1)));
      expect(find.bySemanticsLabel(RegExp('作品分级 R18')), findsOneWidget);
      await notifier.setPixivContent(PixivContentLevel.r18g);
      await tester.pumpAndSettle();
      await tester.tap(find.text('R18G'));
      await tester.pumpAndSettle();
      expect(repository.rankCalls, contains((PixivRankPeriod.weeklyR18g, 1)));
      expect(find.bySemanticsLabel(RegExp('作品分级 R18G')), findsOneWidget);
      await tester.tap(find.byType(PixivImage).first);
      await tester.pumpAndSettle();
      expect(repository.artworkCalls.last, '38');
      expect(
        find.descendant(
          of: find.byType(PixivDetailPage),
          matching: find.text('R18G'),
        ),
        findsOneWidget,
      );
      router.pop();
      await tester.pumpAndSettle();
      await notifier.setPixivContent(PixivContentLevel.allAges);
      await tester.pumpAndSettle();
      expect(repository.rankCalls.last, (PixivRankPeriod.daily, 1));
      expect(find.text('作品 38'), findsNothing);
      expect(find.text('R18G'), findsNothing);
    });

    testWidgets('Pixiv 首页和 Dock 蓝色随分支切换（${style.name}）', (tester) async {
      final container = await _pumpApp(tester, _PixivRepository(), style);
      final router = container.read(goRouterProvider);
      final dock = style == AppInterfaceStyle.liquidGlass
          ? find.byType(LiquidGlassNavBar)
          : find.byType(GlassNavBar);
      ColorScheme palette(Finder f) => Theme.of(tester.element(f)).colorScheme;
      final home = palette(dock);
      router.go('/pixiv');
      await tester.pumpAndSettle();
      expect(palette(dock).primary, AppColors.pixivLight.primary);
      expect(palette(find.text('发现')).primary, AppColors.pixivLight.primary);
      router.go('/mine');
      await tester.pumpAndSettle();
      expect(palette(dock).primary, home.primary);
    });

    testWidgets('Pixiv 设置独立分组并覆盖 Dock (${style.name})', (tester) async {
      final container = await _pumpApp(
        tester,
        _PixivRepository(),
        style,
        settings: _ViewerSettingsStore(),
      );
      container.read(goRouterProvider).go('/pixiv');
      await tester.pumpAndSettle();
      final dock = style == AppInterfaceStyle.liquidGlass
          ? find.byType(LiquidGlassNavBar)
          : find.byType(GlassNavBar);
      await tester.tap(find.byTooltip('Pixiv 线路：自动优选'));
      await tester.pumpAndSettle();

      expect(find.byType(PixivSettingsPage), findsOneWidget);
      expect(find.text('记住密码'), findsNothing);
      expect(find.text('翻页动画'), findsNothing);
      expect(
        Theme.of(tester.element(find.text('启用 Pixiv'))).colorScheme.primary,
        AppColors.pixivLight.primary,
      );
      expect(dock, findsNothing);
      const appChannel = MethodChannel('jm_comic/app');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(appChannel, (call) async {
        calls.add(call);
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(appChannel, null));
      await tester.tap(find.text('R18 / R18G'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'openPixivViewerSettings');
      expect(calls.single.arguments, {'dark': false});
      expect(
        container.read(settingsProvider).pixivContent,
        PixivContentLevel.r18,
      );
      expect(find.text('仅显示全年龄作品'), findsOneWidget);
      await tester.tap(find.text('仅显示全年龄作品'));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).pixivContent,
        PixivContentLevel.allAges,
      );
      AppToast.dismiss();
      if (style == AppInterfaceStyle.liquidGlass) {
        Finder groupFor(String title) => find.ancestor(
              of: find.text(title),
              matching: find.byType(GlassGroupedSection),
            );
        final group = groupFor('启用 Pixiv');
        expect(group, findsOneWidget);
        expect(
          tester.widget<GlassGroupedSection>(group).surfaceStyle,
          GlassSurfaceStyle.solid,
        );
        expect(
          tester.element(groupFor('Pixiv 资料线路')),
          isNot(same(tester.element(group))),
        );
      }
      expect(
        find.descendant(
          of: find.widgetWithText(AppSettingsTile, '启用 Pixiv'),
          matching: find.byType(AppSwitch),
        ),
        findsOneWidget,
      );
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
      final context = tester.element(find.byType(PixivPage));
      await tester.runAsync(
        () => precacheImage(
          ResizeImage(MemoryImage(repository.png), width: 320),
          context,
        ),
      );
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
        expect(find.text('开始阅读'), findsNothing);
        expect(find.text('页面预览'), findsNothing);
        await _showDetailImage(tester, 1);
        expect(find.bySemanticsLabel('第 1 页'), findsOneWidget);
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.byType(PixivPage), findsOneWidget);
        expect(dock, findsOneWidget);
      }
      expect(repository.artworkCalls, ['42', '42']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('从详情点标签搜索并返回后，Dock 切回 Pixiv 停留在发现页', (tester) async {
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.liquidGlass);
    final router = container.read(goRouterProvider);
    router.go('/pixiv');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('31')));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
    await tester.tap(find.text('原创'));
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/pixiv/search',
    );
    expect(repository.searchCalls, [('原创', 1)]);

    await tester.tap(find.text('返回发现'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);

    final dock = find.byType(LiquidGlassNavBar);
    Finder dockTab(String label) => find.descendant(
          of: dock,
          matching: find.bySemanticsLabel(label),
        );
    await tester.tap(dockTab('JM Comic'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/');
    await tester.tap(dockTab('Pixiv'));
    await tester.pumpAndSettle();

    expect(find.text('发现'), findsOneWidget);
    expect(find.text('搜索结果'), findsNothing);
    expect(router.routerDelegate.currentConfiguration.uri.toString(), '/pixiv');
  });

  testWidgets('详情逐页懒加载，限制长图高度并为无效尺寸回退到正方形', (tester) async {
    const viewport = Size(900, 800);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = viewport * 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PixivRepository(
      pageSizes: {
        0: (0, 840),
        1: (320, -1),
        2: (320, 2400),
        3: (4000, 2000),
      },
    )..failSecondImage = false;
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    container.read(goRouterProvider).go('/pixiv/artwork/17');
    await tester.pumpAndSettle();
    expect(find.text('开始阅读'), findsNothing);
    expect(repository.imageCalls, isNot(contains(_image('17', 5))));

    final maxHeight = viewport.height * .78;
    const ratios = [1.0, 1.0, 320 / 2400, 2.0, 320 / 840, 320 / 840];
    for (var index = 0; index < ratios.length; index++) {
      final image = await _showDetailImage(tester, index + 1);
      final widget = tester.widget<PixivImage>(image);
      final rect = tester.getRect(image);
      expect(rect.width / rect.height, closeTo(ratios[index], .019));
      expect(rect.height, lessThanOrEqualTo(maxHeight + .001));
      expect(rect.width, lessThanOrEqualTo(720));
      expect(rect.left, greaterThanOrEqualTo(16));
      expect(rect.right, lessThanOrEqualTo(viewport.width - 16));
      expect(widget.uri, _image('17', index));
      expect(widget.fit, BoxFit.contain);
      expect(widget.cacheWidth, inInclusiveRange(1, 2400));
      if (index == 2) expect(rect.height, closeTo(maxHeight, .001));
      if (index == 3) {
        expect(rect.width, 720);
        expect(widget.cacheWidth, 2400);
      }
    }
    expect(repository.imageCalls, contains(_image('17', 5)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pixiv 固定横向翻页，单页重试后可恢复搜索位置', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(380, 660);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).setDefaultReaderMode(
            'vertical',
          ),
    );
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
    await tester.tap(await _showDetailImage(tester, 1));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderHud), findsOneWidget);
    expect(repository.imageCalls, isNot(contains(_image('17', 5))));
    expect(find.byType(ScrollReaderView), findsNothing);
    expect(find.byTooltip('上下滚动'), findsNothing);
    expect(find.byTooltip('左右翻页'), findsNothing);
    final pager = tester.widget<PageTurnView>(find.byType(PageTurnView));
    pager.controller.jumpToPage(1);
    await tester.pumpAndSettle();
    final progress = container.read(progressStoreProvider) as _Progress;
    expect(
      progress
          .pages[ProgressStore.keyFor('17', ProgressStore.pixivChapter)]?.page,
      2,
    );
    await tester.tap(find.byTooltip('重新加载图片'));
    // 缩略图可双击缩放，等手势识别器确认这是一次单击。
    await tester.pump(kDoubleTapTimeout);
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

    final rank = find.byKey(const ValueKey('rankPicker'));
    expect(tester.getCenter(rank).dy, tester.getCenter(find.text('发现')).dy);
    await tester.tap(rank);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('本周排行')).style?.fontSize, 12);
    expect(
      tester.getTopLeft(find.text('本周排行')).dy,
      greaterThan(tester.getBottomLeft(rank).dy),
    );
    await tester.tap(find.text('本周排行'));
    await tester.pumpAndSettle();
    expect(repository.rankCalls.last, (PixivRankPeriod.weekly, 1));
    expect(find.text('作品 32'), findsOneWidget);

    final filters = find.byWidgetPredicate(
      (widget) =>
          widget is GlassSegmentedControl &&
          widget.segments.any((segment) => segment.label == '漫画'),
    );
    final filter = tester.widget<GlassSegmentedControl>(filters);
    expect(filter.quality, GlassQuality.premium);
    expect(filter.settings, isNull);
    expect(filter.indicatorSettings, isNull);
    expect(filter.dragBehavior, SegmentDragBehavior.selectIndicator);
    expect(
      tester.getTopLeft(filters).dy - tester.getBottomLeft(find.text('原创')).dy,
      greaterThan(8),
    );
    expect(find.byTooltip('搜索说明'), findsNothing);
    expect(find.byTooltip('Pixiv 线路：自动优选'), findsOneWidget);

    expect(find.text('R18'), findsNothing);
    expect(find.text('R18G'), findsNothing);

    await tester.tap(find.text('原创'));
    await tester.pumpAndSettle();
    final searchTitle = find.text('搜索结果');
    final backToDiscovery = find.text('返回发现');
    final searchHeader =
        find.ancestor(of: searchTitle, matching: find.byType(Row)).first;
    expect(searchTitle, findsOneWidget);
    expect(
      tester.getTopLeft(filters).dy - tester.getBottomLeft(searchTitle).dy,
      inInclusiveRange(8, 16),
    );
    expect(
      tester.getTopLeft(filters).dy - tester.getBottomLeft(searchHeader).dy,
      closeTo(8, .001),
    );
    expect(
      tester.getCenter(backToDiscovery).dy,
      closeTo(tester.getCenter(searchTitle).dy, .001),
    );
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

  testWidgets('关闭 Pixiv 后隐藏入口并拒绝发现、搜索与详情深链', (tester) async {
    final repository = _PixivRepository();
    final container = await _pumpApp(
      tester,
      repository,
      AppInterfaceStyle.metal,
      settings: _ViewerSettingsStore()
        ..settings = const AppSettings(pixivEnabled: false),
    );
    final router = container.read(goRouterProvider);
    for (final location in [
      '/pixiv',
      '/pixiv/search?q=sea',
      '/pixiv/artwork/42',
    ]) {
      router.go(location);
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');
    }
    expect(find.text('Pixiv'), findsNothing);
    expect(repository.rankCalls, isEmpty);
    expect(repository.searchCalls, isEmpty);
    expect(repository.artworkCalls, isEmpty);
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).setPixivEnabled(true),
    );
    router.go('/pixiv');
    await tester.pumpAndSettle();
    expect(repository.rankCalls, [(PixivRankPeriod.daily, 1)]);
    router.go('/pixiv?q=sea');
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/pixiv/search',
    );
    expect(repository.searchCalls, [('sea', 1)]);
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
    await tester.tap(await _showDetailImage(tester, 1));
    await tester.pumpAndSettle();
    final reader = find.byType(PixivReaderPage);
    expect(reader, findsOneWidget);
    expect(tester.widget<PixivReaderPage>(reader).initialPage, 1);
    final slider = tester.widget<GlassSlider>(find.byType(GlassSlider));
    expect(slider.settings, isNull);
    expect(slider.quality, isNull);
    expect(
      find.descendant(of: reader, matching: find.byTooltip('更多')),
      findsNothing,
    );
    await tester.tap(find.byTooltip('保存当页原图'));
    await tester.pumpAndSettle();
    expect(saver.files['Pixiv_42_p0.png'], repository.png);
    expect(find.byType(GlassToast), findsOneWidget);
    AppToast.dismiss();

    final pager = tester.widget<PageTurnView>(find.byType(PageTurnView));
    pager.controller.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(find.text('阅读完毕'), findsOneWidget);
    await tester.tap(find.text('返回详情'));
    await tester.pumpAndSettle();
    expect(find.byType(PixivDetailPage), findsOneWidget);
    await _centerOn(tester, find.text('原创'));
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
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final systemModes = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
        systemModes.add(call.arguments as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    container.read(goRouterProvider).go('/pixiv/artwork/17/read?page=3');
    await tester.pumpAndSettle();
    expect(find.text('多页作品 · 第 3/6 页'), findsOneWidget);
    expect(find.text('已读 3/6'), findsOneWidget);
    expect(repository.artworkCalls, ['17']);
    final page = find.byWidgetPredicate(
      (widget) => widget is PixivImage && widget.semanticLabel == '第 3 张图片',
    );
    final pageRect = tester.getRect(page);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('已读 3/6'), findsNothing);
    expect(tester.getRect(page), pageRect);
    await tester.tapAt(tester.getCenter(find.byType(PageTurnView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('已读 3/6'), findsOneWidget);
    expect(tester.getRect(page), pageRect);
    expect(systemModes, ['SystemUiMode.edgeToEdge']);
  });

  testWidgets('双指微移立即缩放，单指接续平移，缩回后横滑可翻页', (tester) async {
    final container = await _pumpApp(
      tester,
      _PixivRepository()..failSecondImage = false,
      AppInterfaceStyle.liquidGlass,
    );
    container.read(goRouterProvider).go('/pixiv/artwork/17/read');
    await tester.pumpAndSettle();
    final view = find.byType(PageTurnView);
    final pager = tester.widget<PageTurnView>(view).controller;
    final image = find.byWidgetPredicate(
      (w) => w is PixivImage && w.semanticLabel == '第 1 张图片',
    );
    final original = tester.getRect(image);
    final center = original.center;
    final left = await tester.startGesture(center - const Offset(50, 0));
    final right = await tester.startGesture(center + const Offset(50, 0));
    await tester.pump();
    await left.moveBy(const Offset(-2, 0));
    await right.moveBy(const Offset(2, 0));
    await tester.pump();
    expect(tester.getRect(image).width, closeTo(original.width * 1.04, .01));
    expect((tester.getCenter(image) - center).distance, lessThan(.01));
    await left.moveBy(const Offset(-48, 0));
    await right.moveBy(const Offset(48, 0));
    await tester.pump();
    expect(tester.getRect(image).width, closeTo(original.width * 2, .01));
    await right.up();
    await left.moveBy(const Offset(15, 8));
    await tester.pump();
    expect(tester.getCenter(image).dx, closeTo(center.dx + 15, .01));
    expect(pager.page, 0);
    final other = await tester.startGesture(center + const Offset(100, 0));
    await other.moveTo(center - const Offset(20, 0));
    await other.cancel();
    await left.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(image), original);
    expect(tester.widget<PageTurnView>(view).physics, isNull);
    await tester.drag(view, Offset(-original.width * .75, 0));
    await tester.pumpAndSettle();
    expect(pager.page, 1);
  });

  testWidgets('Pixiv 逐页切换、缩放锁定和交互侧滑', (tester) async {
    final saver = MemoryReaderImageSaver();
    final container = await _pumpApp(
      tester,
      _PixivRepository()..failSecondImage = false,
      AppInterfaceStyle.liquidGlass,
      saver: saver,
    );
    final router = container.read(goRouterProvider);
    router.go('/pixiv/artwork/17');
    await tester.pumpAndSettle();
    await tester.tap(await _showDetailImage(tester, 1));
    await tester.pumpAndSettle();

    final reader = find.byType(PixivReaderPage);
    final route = ModalRoute.of(tester.element(reader))!;
    final view = find.byType(PageTurnView);
    final pager = tester.widget<PageTurnView>(view).controller;
    final next = tester.getTopRight(view) + const Offset(-100, 250);
    await tester.tapAt(next);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 110));
    expect(pager.page, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.text('多页作品 · 第 2/6 页'), findsOneWidget);
    await tester.tap(find.byTooltip('保存当页原图'));
    await tester.pumpAndSettle();
    expect(saver.files.keys, ['Pixiv_17_p1.png']);
    AppToast.dismiss();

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
    await tester.tap(await _showDetailImage(tester, 6));
    await tester.pumpAndSettle();
    expect(tester.widget<PixivReaderPage>(reader).initialPage, 6);
    expect(tester.takeException(), isNull);
  });
}
