import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/di/providers.dart';
import 'package:jm_comic/core/ui/app_toast.dart';
import 'package:jm_comic/core/ui/glass/app_glass.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/repositories/home_repository.dart';
import 'package:jm_comic/data/sources/jm_api_client.dart';
import 'package:jm_comic/features/album/album_page.dart';
import 'package:jm_comic/features/home/home_page.dart';
import 'package:jm_comic/features/home/widgets/feed_skeleton.dart';
import 'package:jm_comic/features/home/widgets/hero_banner.dart';
import 'package:jm_comic/features/reader/reader_mode.dart';
import 'package:jm_comic/features/reader/reader_page.dart';
import 'package:jm_comic/features/search/search_page.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_env.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStores);

  testWidgets('首页引导失败后重新加载，显示骨架并恢复内容', (tester) async {
    final api = FakeJmApi();
    final pending = Completer<JmApi>();
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jmApiProvider.overrideWithValue(api),
          jmBootstrapProvider.overrideWith((ref) async {
            if (++attempts == 1) throw Exception('首页请求异常');
            return pending.future;
          }),
          homeRepositoryProvider.overrideWith((ref) async {
            final api = await ref.watch(jmBootstrapProvider.future);
            return HomeRepository(api: api);
          }),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('首页请求异常'), findsNothing);
    expect(find.text('查看错误日志'), findsOneWidget);
    await tester.tap(find.text('重新加载'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FeedSkeleton), findsOneWidget);
    expect(find.text('重新加载'), findsNothing);
    expect(attempts, 2);
    pending.complete(api);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(HeroBanner), findsOneWidget);
    expect(api.filterQueries, hasLength(1));
  });

  testWidgets('详情页重试会重新引导，等待期间隐藏旧错误，再失败仍能重试', (tester) async {
    var attempts = 0;
    final pending = Completer<JmApi>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jmBootstrapProvider.overrideWith((ref) async {
            attempts++;
            if (attempts == 1) throw Exception('首次连接错误');
            return pending.future;
          }),
        ],
        child: const MaterialApp(home: AlbumPage(albumId: '1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('首次连接错误'), findsNothing);
    expect(find.text('查看错误日志'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2);
    expect(find.text('正在加载详情'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    pending.completeError(Exception('再次连接错误'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('再次连接错误'), findsNothing);
    await tester.tap(find.text('查看错误日志'));
    await tester.pumpAndSettle();
    expect(find.textContaining('再次连接错误'), findsOneWidget);
  });

  testWidgets('搜索失败后清空输入框，重试仍会发出请求', (tester) async {
    var attempts = 0;
    final pending = Completer<JmApi>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jmBootstrapProvider.overrideWith((ref) async {
            if (++attempts == 1) throw Exception('搜索连接错误');
            return pending.future;
          }),
        ],
        child: const MaterialApp(home: SearchPage(initialQuery: '测试')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('搜索连接错误'), findsNothing);
    await tester.enterText(find.byType(EditableText), '');
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(attempts, 2);
    expect(find.byType(AppProgressIndicator), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    pending.completeError(Exception('再次连接错误'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
  });

  for (final mode in ReaderMode.values) {
    testWidgets('$mode 单页重试立即显示进度，再失败恢复按钮', (tester) async {
      final pending = Completer<Uint8List?>();
      var calls = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(_Settings.new)],
          child: MaterialApp(
            home: ReaderPageFrame(
              child: ReaderView(
                title: '阅读器',
                total: 1,
                initialPage: 1,
                mode: mode,
                onExit: () {},
                loadPage: (_) async {
                  calls++;
                  if (calls == 1) return null;
                  return pending.future;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('重试'));
      // 竖读仍支持整屏双击缩放，等识别器确认单击。
      if (mode == ReaderMode.vertical) await tester.pump(kDoubleTapTimeout);
      await tester.pump();
      expect(calls, 2);
      expect(find.text('重试'), findsNothing);
      expect(find.byType(AppProgressIndicator), findsOneWidget);
      pending.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('重试'), findsOneWidget);
    });
  }

  for (final style in AppInterfaceStyle.values) {
    testWidgets('$style 失败提示按需打开长日志，关闭后不再显示', (tester) async {
      final details = List.filled(80, '连接超时 123456789').join('\n');
      await tester.pumpWidget(
        LiquidGlassWidgets.wrap(
          theme: AppGlassTheme.preset,
          brightnessResolver: Theme.maybeBrightnessOf,
          child: MaterialApp(
            builder: (_, child) =>
                InterfaceStyleScope(style: style, child: child!),
            home: const Scaffold(body: Text('测试')),
          ),
        ),
      );
      AppToast.showError(tester.element(find.text('测试')), '请求失败', details);
      await tester.pumpAndSettle();
      expect(find.text('请求失败'), findsOneWidget);
      expect(find.text(details), findsNothing);
      await tester.tap(find.text('查看错误日志'));
      await tester.pumpAndSettle();
      expect(find.text(details), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text(details), findsNothing);
    });
  }
}
