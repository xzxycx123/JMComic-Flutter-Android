import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/data/local/download_store.dart';
import 'package:jm_comic/data/models/download_record.dart';
import 'package:jm_comic/features/mine/cache_page.dart';

import '../helpers/test_env.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStores();
  });

  setUp(() async {
    await clearTestBoxes();
  });

  testWidgets('缓存书架只展示成功导出的漫画，打开 PDF 并确认移除记录', (tester) async {
    final history = MemoryDownloadHistory();
    addTearDown(history.dispose);
    for (final item in const [
      DownloadRecord(
        workId: 'a',
        albumId: '1',
        title: '离线测试',
        state: DownloadState.succeeded,
        pdfUri: 'content://books/1',
        pageCount: 42,
      ),
      DownloadRecord(
        workId: 'b',
        albumId: '2',
        state: DownloadState.failed,
        pdfPath: 'old.pdf',
      ),
      DownloadRecord(
        workId: 'c',
        albumId: '3',
        state: DownloadState.succeeded,
        pdfUri: ' ',
      ),
      DownloadRecord(workId: 'd', albumId: '4'),
    ]) {
      await history.add(item);
    }
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, state) => const CachePage()),
        GoRoute(
          path: '/pdf',
          builder: (_, state) => Text(state.uri.queryParameters['uri']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [downloadHistoryProvider.overrideWithValue(history)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('移除记录'), findsOneWidget);
    expect(find.text('42 页'), findsOneWidget);
    await tester.tap(find.text('离线测试'));
    await tester.pumpAndSettle();
    expect(find.text('content://books/1'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('移除记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(history.records, hasLength(4));
    await tester.tap(find.byTooltip('移除记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(history.records, hasLength(3));
    expect(find.text('暂无缓存内容'), findsOneWidget);
    expect(find.text('前往下载'), findsOneWidget);
  });
}
