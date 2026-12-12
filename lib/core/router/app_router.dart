import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/local/settings_store.dart';
import '../../features/album/album_page.dart';
import '../../features/auth/login_page.dart';
import '../../features/collect/collect_page.dart';
import '../../features/download/download_page.dart';
import '../../features/home/home_page.dart';
import '../../features/mine/about_page.dart';
import '../../features/mine/cache_page.dart';
import '../../features/mine/daily_check_in_page.dart';
import '../../features/mine/jm_settings_page.dart';
import '../../features/mine/mine_page.dart';
import '../../features/mine/read_history_page.dart';
import '../../features/mine/settings_page.dart';
import '../../features/pdf/pdf_viewer_page.dart';
import '../../features/pixiv/pixiv_detail_page.dart';
import '../../features/pixiv/pixiv_page.dart';
import '../../features/pixiv/pixiv_providers.dart';
import '../../features/pixiv/pixiv_reader_page.dart';
import '../../features/pixiv/pixiv_settings_section.dart';
import '../../features/reader/reader_mode.dart';
import '../../features/reader/reader_page.dart';
import '../../features/search/search_page.dart';
import '../../features/search/search_providers.dart' as search;
import '../../features/shell/shell_page.dart';
import 'app_exit_guard.dart';

/// 全局路由表：三个常驻分支及覆盖底栏的详情、搜索和阅读页面。
///
/// 设置和缓存页覆盖底栏。直接打开链接时，返回「我的」。
final Provider<GoRouter> goRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final pixivEnabled =
      settingsProvider.select((settings) => settings.pixivEnabled);
  final platforms =
      settingsProvider.select((s) => (jm: s.jmEnabled, pixiv: s.pixivEnabled));
  final refresh = ValueNotifier(ref.read(platforms));
  ref.listen(platforms, (_, enabled) => refresh.value = enabled);
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (_, state) {
      final path = state.uri.path;
      if (path == '/mine/settings' &&
          state.uri.queryParameters['section'] == 'pixiv') {
        return '/mine/settings/pixiv';
      }
      if (!refresh.value.jm &&
          (path == '/' ||
              path == '/search' ||
              path == '/reader' ||
              path.startsWith('/album/') ||
              path == '/collect' ||
              path == '/mine/check-in' ||
              path == '/login' ||
              path == '/download')) {
        return refresh.value.pixiv ? '/pixiv' : '/mine';
      }
      if (!refresh.value.pixiv &&
          (path == '/pixiv' || path.startsWith('/pixiv/'))) {
        return refresh.value.jm ? '/' : '/mine';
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
                builder: (context, state) => Consumer(
                  builder: (context, ref, _) =>
                      ref.watch(settingsProvider.select((s) => s.jmEnabled))
                          ? const HomePage()
                          : const SizedBox.shrink(),
                ),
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
                    builder: (context, state) => const SettingsPage(),
                  ),
                  GoRoute(
                    path: 'settings/jm',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => const JmSettingsPage(),
                  ),
                  GoRoute(
                    path: 'settings/pixiv',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => const PixivSettingsPage(),
                  ),
                  GoRoute(
                    path: 'cache',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => const CachePage(),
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
        redirect: (_, state) => '/mine/cache',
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
        path: '/pixiv/search',
        builder: (context, state) => ProviderScope(
          key: state.pageKey,
          overrides: [
            pixivSearchProvider.overrideWith(PixivSearchController.new),
          ],
          child: PixivPage(
            query: state.uri.queryParameters['q'],
            authorId: state.uri.queryParameters['author'],
          ),
        ),
      ),
      GoRoute(
        path: '/pixiv/artwork/:id',
        builder: (context, state) => PixivDetailPage(
          id: state.pathParameters['id'] ?? '',
        ),
        routes: [
          GoRoute(
            path: 'read',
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
