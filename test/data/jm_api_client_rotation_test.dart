import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/network/api_exception.dart';
import 'package:jm_comic/core/network/dio_factory.dart';
import 'package:jm_comic/data/local/endpoint_store.dart';
import 'package:jm_comic/data/sources/jm_api_client.dart';
import 'package:jm_comic/data/sources/jm_crypto.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_env.dart';

/// 按 host 分流返回的 stub adapter（DioAdapter 的路由匹配会忽略 host，不能用）。
class _HostStubAdapter implements HttpClientAdapter {
  _HostStubAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;
  final List<String> visited = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    visited.add(options.uri.host);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

const String _ts = '1700566805';

ResponseBody _json(String text, [int status = 200]) => ResponseBody.fromString(
      text,
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json; charset=utf-8'],
      },
    );

String _envelope(dynamic payload) {
  final data = JmCrypto.encryptPayload(jsonEncode(payload), _ts);
  return jsonEncode(<String, dynamic>{'code': 200, 'data': data});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Dio dio;
  late _HostStubAdapter adapter;
  late EndpointStore store;
  late JmApiClient client;

  setUp(() async {
    await initTestStores();
    final prefs = await testPreferences();
    await prefs.clear();
    store = EndpointStore(prefs);

    dio = Dio(BaseOptions(responseType: ResponseType.plain));
    adapter = _HostStubAdapter((options) {
      if (options.uri.host == 'dead.example.com') {
        // 能连上但被重定向到引导页：HTTP 200 + HTML
        return _json('<html>禁漫娘</html>');
      }
      return _json(_envelope(Fixtures.promote()));
    });
    dio.httpClientAdapter = adapter;

    client = JmApiClient(
      store: store,
      dio: dio,
      cookieJar: JmCookieJar(),
      timestampProvider: () => _ts,
    );
  });

  test('首条评论线路挂起时使用备用结果并取消首条', () async {
    final pending = Completer<ResponseBody>();
    late CancelToken slow;
    final first = store.apiHosts.first;
    dio.httpClientAdapter = _HostStubAdapter((options) {
      expect(options.uri.path, '/forum');
      if (options.uri.host == first) {
        slow = options.cancelToken!;
        return pending.future;
      }
      return _json(_envelope({'list': [], 'total': 0}));
    });
    final page = await client
        .fetchComments(albumId: '100')
        .timeout(const Duration(seconds: 2));
    expect(page.items, isEmpty);
    await slow.whenCancel.timeout(const Duration(seconds: 1));
    expect(slow.isCancelled, isTrue);
    expect(store.isCoolingDown(first), isFalse);
    pending.complete(_json(''));
  });

  test('首屏评论最多预取四本，首读复用，刷新和翻页独立取数', () async {
    final route = _HostStubAdapter((options) {
      expect(options.uri.path, '/forum');
      return _json(_envelope({'list': [], 'total': 0}));
    });
    dio.httpClientAdapter = route;
    client.warmComments(['1', '2', '3', '4', '5']);
    await client.fetchComments(albumId: '1');
    expect(route.visited, hasLength(4));
    await client.fetchComments(albumId: '1');
    await client.fetchComments(albumId: '2', page: 2);
    await client.fetchComments(albumId: '2');
    expect(route.visited, hasLength(6));
    client.restoreCookies({});
    await client.fetchComments(albumId: '3');
    expect(route.visited, hasLength(7));
  });

  test('卡片和详情共享在途请求，手动重载重新取数', () async {
    final pending = Completer<ResponseBody>();
    final started = Completer<void>();
    final route = _HostStubAdapter((options) {
      if (started.isCompleted) {
        return _json(_envelope({'id': '100', 'name': '刷新'}));
      }
      started.complete();
      return pending.future;
    });
    dio.httpClientAdapter = route;
    final meta = client.fetchAlbumMeta('100');
    final detail = client.getAlbum('100');
    await started.future;
    pending.complete(_json(_envelope({'id': '100', 'name': '样本'})));
    await meta;
    expect((await detail).title, '样本');
    expect(route.visited, hasLength(1));
    expect((await client.getAlbum('100')).title, '刷新');
    expect(route.visited, hasLength(2));
  });

  test('首台线路返回 HTML 时自动换线，并把成功线路记为 activeHost', () async {
    await store.setManualHost('dead.example.com');

    final modules = await client.fetchPromote();

    expect(modules, isNotEmpty);
    expect(adapter.visited.first, 'dead.example.com');
    expect(client.apiHost, isNot('dead.example.com'));
    expect(store.isCoolingDown('dead.example.com'), isTrue);
    expect(store.healthOf(client.apiHost)?.ok, isTrue);
  });

  test('单次请求到期取消连接，记录超时并切换到下一条线路', () async {
    const slowHost = 'slow.example.com';
    await store.setManualHost(slowHost);
    final pending = Completer<ResponseBody>();
    late CancelToken requestToken;
    final timeoutAdapter = _HostStubAdapter((options) {
      if (options.uri.host == slowHost) {
        requestToken = options.cancelToken!;
        return pending.future;
      }
      return _json(_envelope(Fixtures.promote()));
    });
    dio.httpClientAdapter = timeoutAdapter;
    final timeoutClient = JmApiClient(
      store: store,
      dio: dio,
      cookieJar: JmCookieJar(),
      timestampProvider: () => _ts,
      attemptTimeout: const Duration(milliseconds: 100),
    );

    expect(await timeoutClient.fetchPromote(), isNotEmpty);
    expect(requestToken.isCancelled, isTrue);
    expect(timeoutAdapter.visited.first, slowHost);
    expect(store.healthOf(slowHost)?.status, 'timeout');
    pending.complete(_json(''));
  });

  test('成功线路会被置顶：下一次请求不再先撞失败线路', () async {
    await store.setManualHost('dead.example.com');
    await client.fetchPromote();
    final working = client.apiHost;

    adapter.visited.clear();
    await client.fetchPromote();

    // 手填线路仍然第一（显式选择），紧随其后就是上次成功的线路。
    expect(adapter.visited.take(2), <String>['dead.example.com', working]);
  });

  test('全部线路失败时抛 JmApiException 并列出尝试过的线路', () async {
    dio.httpClientAdapter =
        _HostStubAdapter((options) => _json('<html>blocked</html>'));

    await expectLater(
      client.fetchPromote(),
      throwsA(
        isA<JmApiException>().having(
          (error) => error.message,
          'message',
          contains('所有 API 线路均连接失败'),
        ),
      ),
    );
    expect(store.apiHealth.where((item) => item.ok), isEmpty);
  });

  group('分流切换', () {
    test('switchApiHost：拉目标线路 /setting 并更新图床', () async {
      dio.httpClientAdapter = _HostStubAdapter((options) {
        if (options.uri.host == 'www.cdngwc.net' &&
            options.uri.path == '/setting') {
          return _json(
            _envelope(<String, dynamic>{
              'jm3_version': '2.1.13',
              'img_host': 'https://cdn-switch.example.com',
            }),
          );
        }
        return _json(_envelope(Fixtures.promote()));
      });

      final ok = await client.switchApiHost('www.cdngwc.net');

      expect(ok, isTrue);
      expect(client.apiHost, 'www.cdngwc.net');
      expect(client.imageHost, 'cdn-switch.example.com');
      expect(store.healthOf('www.cdngwc.net')?.ok, isTrue);
      expect(client.availableHosts, contains('www.cdngwc.net'));
    });

    test('目标线路不可用时返回 false，且保留原线路', () async {
      final before = client.apiHost;
      dio.httpClientAdapter =
          _HostStubAdapter((options) => _json('<html>blocked</html>'));

      final ok = await client.switchApiHost('www.cdngwc.club');

      expect(ok, isFalse);
      expect(client.apiHost, before);
      expect(store.healthOf('www.cdngwc.club')?.ok, isFalse);
    });

    test('非法域名直接拒绝', () async {
      expect(await client.switchApiHost('not a host'), isFalse);
    });
  });
}
