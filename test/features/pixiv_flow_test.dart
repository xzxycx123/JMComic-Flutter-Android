import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:jm_comic/app.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/router/app_router.dart';
import 'package:jm_comic/data/local/download_store.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';
import 'package:jm_comic/data/repositories/home_repository.dart';
import 'package:jm_comic/data/repositories/pixiv_repository.dart';
import 'package:jm_comic/features/pixiv/pixiv_image.dart';
import 'package:jm_comic/features/pixiv/pixiv_page.dart';
import 'package:jm_comic/features/pixiv/pixiv_providers.dart';
import 'package:jm_comic/features/pixiv/pixiv_reader_page.dart';
import 'package:jm_comic/features/shell/glass_nav_bar.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_env.dart';

Uri _image(String id, int page) =>
    Uri.https('i.pximg.net', '/${id}_p$page.jpg');

PixivSearchHit _hit(String id) => PixivSearchHit(
      id: id,
      title: '作品 $id',
      author: '画家',
      thumbnail: Uri.https('i.pximg.net', '/thumb/${id}_p0.jpg'),
    );

class _PixivRepository extends Fake implements PixivRepository {
  final firstSearch = Completer<PixivSearchPage>();
  final searchCalls = <(String, int)>[];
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
    for (final (index, topic) in PixivTopic.values.indexed) {
      if (query == topic.query) {
        return PixivSearchPage(items: [_hit('${31 + index}')], nextPage: null);
      }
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
  Future<PixivArtwork> loadArtwork(
    String id, {
    CancelToken? cancelToken,
  }) async {
    artworkCalls.add(id);
    final count = id == '42' ? 1 : 6;
    return PixivArtwork(
      title: id == '42' ? '单页作品' : '多页作品',
      author: '画家',
      pages: [
        for (var page = 0; page < count; page++)
          PixivArtworkPage(image: _image(id, page), width: 320, height: 840),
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
  AppInterfaceStyle style,
) async {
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

  testWidgets('打开 Pixiv 即可浏览作品，搜索后返回上次浏览的主题', (tester) async {
    final repository = _PixivRepository();
    final container =
        await _pumpApp(tester, repository, AppInterfaceStyle.metal);
    expect(repository.searchCalls, isEmpty);

    container.read(goRouterProvider).go('/pixiv');
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('作品 31'), findsOneWidget);
    expect(repository.searchCalls, [(PixivTopic.landscape.query, 1)]);

    await tester.tap(find.byKey(const ValueKey(PixivTopic.animals)));
    await tester.pumpAndSettle();
    expect(find.text('作品 32'), findsOneWidget);
    expect(find.text('作品 31'), findsNothing);
    expect(repository.searchCalls.last, (PixivTopic.animals.query, 1));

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
    expect(repository.searchCalls.last, (PixivTopic.animals.query, 1));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
  });

  for (final style in AppInterfaceStyle.values) {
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
      expect(repository.searchCalls, [(PixivTopic.landscape.query, 1)]);
      expect(repository.artworkCalls, isEmpty);
      await _submit(tester, 'empty');
      expect(find.text('暂无符合条件的作品'), findsOneWidget);

      for (final input in ['https://www.pixiv.net/en/artworks/42', '42']) {
        await _submit(tester, input);
        expect(find.byType(PixivReaderPage), findsOneWidget);
        expect(find.text('单页作品'), findsOneWidget);
        expect(dock.hitTestable(), findsNothing);
        final image = tester.widget<PixivImage>(find.byType(PixivImage).first);
        expect(image.semanticLabel, '第 1 页');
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
    expect(find.text('画家 · 6 页'), findsOneWidget);
    expect(repository.imageCalls, isNot(contains(_image('17', 5))));
    final reader = find.byKey(const ValueKey('pixiv-reader-images'));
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
    expect(find.byType(PixivPage), findsOneWidget);
    expect(
      tester.state<ScrollableState>(searchView).position,
      same(searchPosition),
    );
    expect(searchPosition.pixels, offset);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, '海');
    expect(repository.searchCalls, [(PixivTopic.landscape.query, 1), ('海', 1)]);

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
}
