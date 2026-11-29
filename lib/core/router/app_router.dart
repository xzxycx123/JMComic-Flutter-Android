import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/local/settings_store.dart';
import '../../features/album/album_page.dart';
import '../../features/auth/login_page.dart';
import '../../features/collect/collect_page.dart';
import '../../features/download/download_page.dart';
import '../../features/download/history_page.dart';
import '../../features/home/home_page.dart';
import '../../features/mine/about_page.dart';
import '../../features/mine/daily_check_in_page.dart';
import '../../features/mine/mine_page.dart';
import '../../features/mine/read_history_page.dart';
import '../../features/mine/settings_page.dart';
import '../../features/pdf/pdf_viewer_page.dart';
import '../../features/pixiv/pixiv_detail_page.dart';
import '../../features/pixiv/pixiv_page.dart';
import '../../features/pixiv/pixiv_providers.dart';
import '../../features/pixiv/pixiv_reader_page.dart';
import '../../features/reader/reader_mode.dart';
import '../../features/reader/reader_page.dart';
import '../../features/search/search_page.dart';
import '../../features/search/search_providers.dart' as search;
import '../../features/shell/shell_page.dart';
import 'app_exit_guard.dart';

/// 全局路由表：三个常驻分支及覆盖底栏的详情、搜索和阅读页面。
///
/// 下载与历史不再是 dock 的一档，改从「我的」的二级菜单进入（push 到顶层，返回即回我的）。
final Provider<GoRouter> goRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final pixivEnabled =
      settingsProvider.select((settings) => settings.pixivEnabled);
  final refresh = ValueNotifier(ref.read(pixivEnabled));
  ref.listen(pixivEnabled, (_, enabled) => refresh.value = enabled);
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (_, state) {
      final path = state.uri.path;
      if (!refresh.value && (path == '/pixiv' || path.startsWith('/pixiv/'))) {
        return '/';
      }
      if (path == '/pixiv' && state.uri.queryParameters.containsKey('q')) {
        return state.uri.replace(path: '/pixiv/search').toString();
      }
      if (path == '/pixiv/search' &&
          (state.uri.queryParameters['q'] ?? '').trim().isEmpty) {
        return '/pixiv';
      }
      return null;
    },
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppExitGuard(
          child: ShellPage(navigationShell: navigationShell),
        ),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/',
                builder: (context, state) => const HomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/pixiv',
                builder: (context, state) => Consumer(
                  builder: (context, ref, _) => ref.watch(pixivEnabled)
                      ? const PixivPage()
                      : const SizedBox.shrink(),
                ),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'search',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => ProviderScope(
                      key: state.pageKey,
                      overrides: [
                        pixivSearchProvider
                            .overrideWith(PixivSearchController.new),
                      ],
                      child: PixivPage(
                        query: state.uri.queryParameters['q'],
                        authorId: state.uri.queryParameters['author'],
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'artwork/:id',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => PixivDetailPage(
                      id: state.pathParameters['id'] ?? '',
                    ),
                    routes: [
                      GoRoute(
                        path: 'read',
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => PixivReaderPage(
                          id: state.pathParameters['id'] ?? '',
                          initialPage: int.tryParse(
                                state.uri.queryParameters['page'] ?? '',
                              ) ??
                              1,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/mine',
                builder: (context, state) => const MinePage(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'settings',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => SettingsPage(
                      pixivFirst:
                          state.uri.queryParameters['section'] == 'pixiv',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/mine/about',
        builder: (context, state) => const AboutPage(),
      ),
      GoRoute(
        path: '/mine/check-in',
        builder: (context, state) => const DailyCheckInPage(),
      ),
      GoRoute(
        path: '/download',
        builder: (context, state) => const AppExitGuard(child: DownloadPage()),
      ),
      GoRoute(
        path: '/history',
        builder: (context, state) => const HistoryPage(),
      ),
      GoRoute(
        path: '/read-history',
        builder: (context, state) => const ReadHistoryPage(),
      ),
      GoRoute(
        path: '/pdf',
        builder: (context, state) => PdfViewerPage(
          args: PdfViewerArgs.fromQuery(state.uri.queryParameters),
        ),
      ),
      GoRoute(
        path: '/collect',
        builder: (context, state) => const CollectPage(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/search',
        builder: (context, state) => ProviderScope(
          key: state.pageKey,
          overrides: [
            search.searchSortProvider
                .overrideWith((_) => search.kSearchSorts.first),
            search.searchControllerProvider
                .overrideWith(search.SearchController.new),
          ],
          child: SearchPage(
            initialQuery: state.uri.queryParameters['q'],
            forceKeyword: state.uri.queryParameters['mode'] == 'keyword',
          ),
        ),
      ),
      GoRoute(
        path: '/album/:albumId',
        builder: (context, state) => AlbumPage(
          albumId: state.pathParameters['albumId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/reader',
        builder: (context, state) => ReaderPage(
          args: ReaderArgs.fromQuery(state.uri.queryParameters),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  ref.onDispose(refresh.dispose);
  return router;
});
