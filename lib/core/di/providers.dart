import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/check_in_store.dart';
import '../../data/local/download_store.dart';
import '../../data/local/credential_store.dart';
import '../../data/local/endpoint_store.dart';
import '../../data/local/hive_init.dart';
import '../../data/local/progress_store.dart';
import '../../data/local/session_store.dart';
import '../../data/local/settings_store.dart';
import '../../data/local/pixiv_image_cache.dart';
import '../../data/local/pixiv_list_cache.dart';
import '../../data/repositories/album_repository.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/download_repository.dart';
import '../../data/repositories/home_repository.dart';
import '../../data/repositories/pixiv_repository.dart';
import '../../data/repositories/search_repository.dart';
import '../../data/repositories/session_repository.dart';
import '../../data/repositories/update_repository.dart';
import '../../data/sources/app_platform_channel.dart';
import '../../data/sources/github_release_client.dart';
import '../../data/sources/jm_api_client.dart';
import '../../data/sources/jm_endpoint_resolver.dart';
import '../../data/sources/jm_host_probe.dart';
import '../../data/sources/jm_html_scraper.dart';
import '../../data/sources/pdf_reader_channel.dart';
import '../../data/sources/pixiv_api_client.dart';
import '../../data/sources/pixiv_hibi_client.dart';
import '../../data/sources/pixiv_image_mirror.dart';
import '../../data/models/user_session.dart';
import '../../features/download/engine/notification_service.dart';
import '../../features/download/engine/pdf_sink.dart';
import '../constants/jm_constants.dart';
import '../config/app_config.dart';
import '../network/dio_factory.dart';

/// 依赖注入入口：所有跨层对象在这里组装，UI 只 watch provider。
///
/// `main()` 里用 `ProviderScope(overrides: [...])` 注入三个启动期依赖：
/// [sharedPreferencesProvider]、[downloadHistoryProvider]、[cookieJarProvider]。

final Provider<SharedPreferences> sharedPreferencesProvider =
    Provider<SharedPreferences>(
  (ref) => throw StateError('sharedPreferencesProvider 必须在 main() 里 override'),
);

final Provider<DownloadHistory> downloadHistoryProvider =
    Provider<DownloadHistory>(
  (ref) => throw StateError('downloadHistoryProvider 必须在 main() 里 override'),
);

final Provider<JmCookieJar> cookieJarProvider = Provider<JmCookieJar>(
  (ref) => JmCookieJar(),
);

final Provider<EndpointStore> endpointStoreProvider = Provider<EndpointStore>(
  (ref) => EndpointStore(ref.watch(sharedPreferencesProvider)),
);

final Provider<Dio> jmDioProvider = Provider<Dio>((ref) {
  final dio = createJmDio(jar: ref.watch(cookieJarProvider));
  ref.onDispose(dio.close);
  return dio;
});

/// 探测专用 Dio：连接 5s / 收发 8s，避免单台死线路拖垮整轮测速。
final Provider<Dio> jmProbeDioProvider = Provider<Dio>((ref) {
  final dio = createJmDio(
    connectTimeout: const Duration(seconds: 5),
    ioTimeout: const Duration(seconds: 8),
  );
  ref.onDispose(dio.close);
  return dio;
});

final Provider<JmHostProbe> hostProbeProvider = Provider<JmHostProbe>((ref) {
  final appVersion = ref.watch(endpointStoreProvider).appVersion;
  return JmHostProbe(
    dio: ref.watch(jmProbeDioProvider),
    appVersion: appVersion,
  );
});

final Provider<JmEndpointResolver> endpointResolverProvider =
    Provider<JmEndpointResolver>(
  (ref) => JmEndpointResolver(
    dio: ref.watch(jmDioProvider),
    store: ref.watch(endpointStoreProvider),
    probe: ref.watch(hostProbeProvider),
  ),
);

final Provider<JmApi> jmApiProvider = Provider<JmApi>(
  (ref) => JmApiClient(
    store: ref.watch(endpointStoreProvider),
    dio: ref.watch(jmDioProvider),
    cookieJar: ref.watch(cookieJarProvider),
    resolver: ref.watch(endpointResolverProvider),
    autoSwitchHost: () => ref.read(settingsProvider).autoSwitchHost,
    // 站点每次响应都可能轮换会话 cookie（/setting 尤其频繁）。只存登录那一刻的
    // 快照，退出 App 后就变成一串过期 cookie，冷启动会被判「登录失效」。
    onCookiesChanged: ref.read(sessionStoreProvider).writeCookies,
  ),
);

/// 冷启动引导：直接请求 /setting，失败时再发现线路。
/// 失败时抛错，UI 侧展示可重试的错误态。
final FutureProvider<JmApi> jmBootstrapProvider =
    FutureProvider<JmApi>((ref) async {
  final api = ref.watch(jmApiProvider);
  await api.prepare();
  return api;
});

/// 引导失败时下游仓储也会缓存异常，手动重试需要从失败的依赖开始。
void retryFailedBootstrap(WidgetRef ref) {
  if (!ref.exists(jmBootstrapProvider)) return;
  final bootstrap = ref.read(jmBootstrapProvider);
  if (bootstrap.hasError && !bootstrap.isLoading) {
    ref.invalidate(jmBootstrapProvider);
  }
}

/// 线路 / 版本 / cookie 状态快照。
final FutureProvider<UserSession> sessionProvider =
    FutureProvider<UserSession>((ref) async {
  final api = await ref.watch(jmBootstrapProvider.future);
  return api.session;
});

// ---------------------------------------------------------------- 本地存储
final Provider<ProgressStore> progressStoreProvider = Provider<ProgressStore>(
  (ref) => ProgressStore(Hive.box<dynamic>(HiveBoxes.readerProgress)),
);

/// 每日签到的本地日期存储（`jm_check_ins`，键 `yyyy-MM-dd`）。
final Provider<CheckInStore> checkInStoreProvider = Provider<CheckInStore>(
  (ref) => CheckInStore(Hive.box<dynamic>(HiveBoxes.checkIns)),
);

/// 会话 / cookie 持久化（`jm_session`）。放在 DI 层，网络层与账号层都要用。
final Provider<SessionStore> sessionStoreProvider = Provider<SessionStore>(
  (ref) => SessionStore(Hive.box<dynamic>(HiveBoxes.session)),
);

/// 记住密码用的凭据仓库（系统密钥库）。默认实现失败时自动降级为「未保存」。
final Provider<CredentialVault> credentialVaultProvider =
    Provider<CredentialVault>((ref) => SecureCredentialVault());

final Provider<SearchHistoryStore> searchHistoryStoreProvider =
    Provider<SearchHistoryStore>(
  (ref) => SearchHistoryStore(Hive.box<dynamic>(HiveBoxes.searchHistory)),
);

// ---------------------------------------------------------------- 仓储
final FutureProvider<HomeRepository> homeRepositoryProvider =
    FutureProvider<HomeRepository>((ref) async {
  // 游客首页的公开接口可与 /setting 并行，有会话时先等 cookie 轮换。
  final bootstrap = ref.watch(jmBootstrapProvider.future);
  final client = ref.watch(jmApiProvider);
  final api = client is JmApiClient && client.cookieSnapshot.isEmpty
      ? client
      : await bootstrap;
  const scraper = JmHtmlScraper();
  final dio = ref.watch(jmDioProvider);
  return HomeRepository(
    api: api,
    cacheBox: Hive.box<dynamic>(HiveBoxes.feedCache),
    // HTML 兜底：API 全挂时依次试 API 域名与发布页网页域名（含国内 comic18j-*）。
    htmlFallback: () async {
      final hosts = <String>{
        api.apiHost,
        ...JmConstants.webHosts,
      }.where((host) => host.isNotEmpty);
      for (final host in hosts) {
        final feed = await scraper.fetch(dio, host);
        if (feed != null) return feed;
      }
      return null;
    },
  );
});

final FutureProvider<CatalogRepository> catalogRepositoryProvider =
    FutureProvider<CatalogRepository>((ref) async {
  final api = await ref.watch(jmBootstrapProvider.future);
  return CatalogRepository(api);
});

final FutureProvider<SearchRepository> searchRepositoryProvider =
    FutureProvider<SearchRepository>((ref) async {
  final api = await ref.watch(jmBootstrapProvider.future);
  return SearchRepository(
    api: api,
    history: ref.watch(searchHistoryStoreProvider),
  );
});

final _pixivApiProvider = Provider<PixivApiClient>((ref) {
  final dio = createJmDio(
    connectTimeout: const Duration(seconds: 5),
    ioTimeout: const Duration(seconds: 12),
    idleTimeout: const Duration(seconds: 60),
    followRedirects: false,
    userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
        'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
  );
  ref.onDispose(dio.close);
  return PixivApiClient(dio);
});

final pixivImageMirrorProvider = Provider<PixivImageMirror>(
  (ref) => PixivImageMirror(ref.watch(_pixivApiProvider)),
);

final _pixivMetadataCooldown = Provider<Map<Uri, DateTime>>((ref) => {});
final pixivImageCacheProvider =
    Provider<PixivImageCache>((ref) => PixivImageCache());

final Provider<PixivRepository> pixivRepositoryProvider =
    Provider<PixivRepository>((ref) {
  final config = ref.watch(
    settingsProvider.select(
      (s) => (
        s.pixivApiSource,
        s.pixivMetadataBase,
        s.pixivMirrorHost,
        s.pixivContent
      ),
    ),
  );
  return PixivRepository(
    ref.watch(_pixivApiProvider),
    source: config.$1,
    customBase: PixivHibiClient.parseBase(config.$2),
    preferredImageHost: config.$3,
    content: config.$4,
    mirror: ref.watch(pixivImageMirrorProvider),
    metadataCooldown: ref.watch(_pixivMetadataCooldown),
    recentArtworks: {},
    listCache: PixivListCache(
      Hive.box<dynamic>(HiveBoxes.feedCache),
      '${config.$1.name}:${config.$4.name}:${config.$2}',
    ),
    cache: ref.watch(pixivImageCacheProvider),
    preferOfficial: const String.fromEnvironment('JM_PROXY').trim().isNotEmpty,
  );
});

final FutureProvider<AlbumRepository> albumRepositoryProvider =
    FutureProvider<AlbumRepository>((ref) async {
  final api = await ref.watch(jmBootstrapProvider.future);
  return AlbumRepository(
    api: api,
    progress: ref.watch(progressStoreProvider),
  );
});

final Provider<SessionRepository> sessionRepositoryProvider =
    Provider<SessionRepository>(
  (ref) => SessionRepository(
    api: ref.watch(jmApiProvider),
    store: ref.watch(endpointStoreProvider),
    resolver: ref.watch(endpointResolverProvider),
  ),
);

final Provider<PdfSink> pdfSinkProvider =
    Provider<PdfSink>((ref) => FallbackPdfSink());

/// 内置 PDF 阅读器（Android PdfRenderer 通道）。
final Provider<PdfReader> pdfReaderProvider =
    Provider<PdfReader>((ref) => PdfReaderChannel());

final Provider<DownloadNotificationService> downloadNotificationProvider =
    Provider<DownloadNotificationService>(
  (ref) => DownloadNotificationService(),
);

final Provider<DownloadRepository> downloadRepositoryProvider =
    Provider<DownloadRepository>(
  (ref) => DownloadRepository(
    apiLoader: () => ref.read(jmBootstrapProvider.future),
    history: ref.watch(downloadHistoryProvider),
    sink: ref.watch(pdfSinkProvider),
    notifications: ref.watch(downloadNotificationProvider),
  ),
);

// ---------------------------------------------------------------- 自动更新
/// GitHub 专用 Dio：不带 JM 的 cookie / 轮换拦截器，只给发布页取数与下包用。
final Provider<Dio> releaseDioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      responseType: ResponseType.plain,
      followRedirects: true,
      maxRedirects: 5,
      headers: <String, dynamic>{
        'User-Agent': '${AppConfig.appName}-Android/${AppConfig.appVersion}',
      },
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final Provider<AppPlatformChannel> appPlatformChannelProvider =
    Provider<AppPlatformChannel>((ref) => AppPlatformChannel());

final Provider<GithubReleaseClient> githubReleaseClientProvider =
    Provider<GithubReleaseClient>(
  (ref) => GithubReleaseClient(dio: ref.watch(releaseDioProvider)),
);

final Provider<UpdateRepository> updateRepositoryProvider =
    Provider<UpdateRepository>(
  (ref) => UpdateRepository(
    client: ref.watch(githubReleaseClientProvider),
    channel: ref.watch(appPlatformChannelProvider),
    downloadDio: ref.watch(releaseDioProvider),
  ),
);
