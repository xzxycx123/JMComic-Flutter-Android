import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/network/dio_factory.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';
import 'package:jm_comic/data/repositories/pixiv_repository.dart';
import 'package:jm_comic/data/sources/pixiv_api_client.dart';
import 'package:jm_comic/data/sources/pixiv_image_mirror.dart';
import 'package:jm_comic/features/pixiv/pixiv_input.dart';

String _image(String id, int page) =>
    'https://i.pximg.net/img-master/img/2026/01/01/00/00/00/${id}_p${page}_master1200.jpg';

Map<String, Object?> _result(String id) => {
      'id': id,
      'title': '山与海',
      'userName': '画家',
      'illustType': 0,
      'xRestrict': 0,
      'restrict': 0,
      'sl': 2,
      'isUnlisted': false,
      'isMasked': false,
      'visibilityScope': 0,
      'tags': ['風景'],
      'url': _image(id, 0),
    };

Map<String, Object?> _artwork(String id, int pageCount) => {
      ..._result(id),
      'pageCount': pageCount,
      'isLoginOnly': false,
      'locationMask': false,
      'tags': {
        'tags': [
          {'tag': '風景'},
        ],
      },
    };

ResponseBody _json(Object? body) => ResponseBody.fromString(
      jsonEncode({'error': false, 'body': body}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _rawJson(Object? data) => ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _appHit(int id) => {
      'id': id,
      'title': '全年龄样本',
      'type': 'illust',
      'x_restrict': 0,
      'sanity_level': 2,
      'restrict': 0,
      'visible': true,
      'is_muted': false,
      'user': {'id': 7, 'name': '画师'},
      'tags': [
        {'name': '插画'},
      ],
      'page_count': 2,
      'total_bookmarks': 15,
      'image_urls': {'medium': _image('$id', 0)},
    };

class _PixivAdapter implements HttpClientAdapter {
  _PixivAdapter(this.reply);

  final FutureOr<ResponseBody> Function(RequestOptions request) reply;
  final requests = <RequestOptions>[];
  final cancellations = <Future<void>?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    cancellations.add(cancelFuture);
    return reply(options);
  }

  @override
  void close({bool force = false}) {}
}

PixivRepository _repository(_PixivAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  addTearDown(dio.close);
  return PixivRepository(PixivApiClient(dio));
}

void main() {
  test('国内、官网与 Viewer 使用各自的接口；自动模式冷却失败网关', () async {
    final adapter = _PixivAdapter((request) {
      if (request.uri.host == 'api.cocomi.eu.org') {
        return ResponseBody.fromString('', 503);
      }
      if (request.uri.host == 'www.pixiv.net') {
        return _json({
          'illustManga': {
            'data': [_result('51')],
            'lastPage': 1,
          },
        });
      }
      return _rawJson({
        'illusts': [
          _appHit(52),
          {..._appHit(53), 'sanity_level': 4},
          {..._appHit(54), 'x_restrict': 1},
          {
            ..._appHit(55),
            'tags': [
              {'name': 'タグ（Ｒ―１８ Ｇ）'},
            ],
          },
          {..._appHit(56), 'visible': false},
        ],
        'next_url': 'https://unexpected.test/',
      });
    });
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final api = PixivApiClient(dio);
    final cooldown = <Uri, DateTime>{};
    final auto = PixivRepository(
      api,
      source: PixivApiSource.auto,
      metadataCooldown: cooldown,
    );
    final rank = await auto.ranking(PixivRankPeriod.rookie, 1);
    expect(rank.items.map((item) => item.id), ['52']);
    expect(rank.items.single.pageCount, 2);
    expect(rank.items.single.bookmarks, 15);
    expect(rank.nextPage, 2);
    expect(
      adapter.requests.map((r) => r.uri.host),
      ['api.cocomi.eu.org', 'api.pxve.cc'],
    );
    expect(adapter.requests.last.uri.path, '/api/pixiv/rank');
    expect(adapter.requests.last.uri.queryParameters['mode'], 'week_rookie');
    await auto.ranking(PixivRankPeriod.rookie, 2);
    expect(adapter.requests.last.uri.host, 'api.pxve.cc');
    expect(adapter.requests.last.uri.queryParameters['page'], '2');
    expect(adapter.requests.length, 3);

    final domestic = PixivRepository(
      api,
      source: PixivApiSource.domestic,
      customBase: Uri.parse('https://test.example/api/pixiv'),
    );
    await domestic.search('插画', 1);
    expect(adapter.requests.last.uri.host, 'test.example');
    final viewer = PixivRepository(api, source: PixivApiSource.pictures);
    await viewer.search('插画', 1);
    expect(adapter.requests.last.uri.host, 'api.pxve.cc');
    final official = PixivRepository(api);
    expect((await official.search('插画', 1)).items.single.id, '51');
    expect(adapter.requests.last.uri.host, 'www.pixiv.net');
  });

  test('官网榜单核对作品安全分级和标签后才返回缩略图任务', () async {
    Map<String, Object?> row(int id) => {
          'illust_id': id,
          'url': _image('$id', 0),
          'is_masked': false,
          'tags': ['插画'],
          'illust_content_type': {
            'sexual': 0,
            'grotesque': false,
            'violent': false,
          },
        };
    final adapter = _PixivAdapter((request) {
      if (request.uri.path == '/ranking.php') {
        return _rawJson({
          'next': 2,
          'contents': [
            row(10),
            row(11),
            {...row(12), 'is_masked': true},
            {
              ...row(13),
              'tags': ['R－１８Ｇ'],
            },
          ],
        });
      }
      return request.uri.path.endsWith('/10')
          ? _json(_artwork('10', 2))
          : _json({..._artwork('11', 1), 'sl': 4});
    });
    final page = await _repository(adapter).ranking(PixivRankPeriod.weekly, 1);
    expect(page.items.map((item) => item.id), ['10']);
    expect(page.nextPage, 2);
    expect(adapter.requests.first.uri.queryParameters['mode'], 'weekly');
    expect(adapter.requests.map((request) => request.uri.path), [
      '/ranking.php',
      '/ajax/illust/10',
      '/ajax/illust/11',
    ]);
  });

  test('Viewer 图床允许已知同图重定向，HTML 进入冷却并回退', () async {
    var html = false;
    final adapter = _PixivAdapter((request) {
      if (request.uri.host == 'api.pxve.cc') {
        return html
            ? ResponseBody.fromString(
                '<html></html>',
                200,
                headers: {
                  Headers.contentTypeHeader: ['text/html'],
                },
              )
            : ResponseBody.fromString(
                '',
                301,
                headers: {
                  'location': [
                    'https://i.pixiv.re${request.uri.path.substring(6)}',
                  ],
                },
              );
      }
      return ResponseBody.fromBytes(
        [8],
        200,
        headers: {
          Headers.contentTypeHeader: ['image/jpeg'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final mirror = PixivImageMirror(PixivApiClient(dio));
    final canonical = Uri.parse(_image('10', 0));
    expect(await mirror.load(canonical, preferredHost: ''), [8]);
    expect(adapter.requests.first.uri.path, '/pximg${canonical.path}');
    expect(adapter.requests.first.headers['Origin'], 'https://pixiv.pictures');
    expect(adapter.requests.last.uri.host, 'i.pixiv.re');
    expect(adapter.requests.last.uri.path, canonical.path);
    html = true;
    expect(await mirror.load(canonical, preferredHost: ''), [8]);
    expect(adapter.requests.last.uri.host, 'i.pixiv.nl');
    await mirror.load(canonical, preferredHost: '');
    expect(adapter.requests.where((r) => r.uri.host == 'api.pxve.cc'),
        hasLength(2),);
  });

  test('识别关键词、作品 ID、官方作品链接和无效链接', () {
    expect(
      resolvePixivInput('  森林 / 猫  '),
      (
        kind: PixivInputKind.keyword,
        value: '森林 / 猫',
      ),
    );
    for (final input in [
      ' 123 ',
      'https://www.pixiv.net/artworks/123?utm_source=test',
      'https://www.pixiv.net/en/artworks/123#image',
      'pixiv.net/artworks/123',
      'https://pixiv.pictures/artworks/123',
      'https://pixiv.pictures/illusts/123',
      'https://pixiv.pictures/illust/123',
      'pixiv.pictures/i/123?from=test',
    ]) {
      expect(
        resolvePixivInput(input),
        (kind: PixivInputKind.artwork, value: '123'),
      );
    }
    for (final input in [
      'https://www.pixiv.net.evil.test/artworks/123',
      'https://www.pixiv.net@evil.test/artworks/123',
      'https://www.pixiv.net/users/123',
      'https://www.pixiv.net/artworks/12%2F3',
      'http://pixiv.pictures/i/123',
      'https://pixiv.pictures.evil.test/artworks/123',
      'pixiv.pictures.evil.test/artworks/123',
      'https://pixiv.pictures@evil.test/artworks/123',
      'https://pixiv.pictures:444/artworks/123',
      'https://pixiv.pictures/users/123',
      'https://pixiv.pictures/i/123/extra',
      'https://pixiv.pictures/users/../i/123',
      'https://pixiv.pictures/users/%2e%2e/i/123',
      '0',
    ]) {
      expect(resolvePixivInput(input).kind, PixivInputKind.invalid);
    }
    expect(resolvePixivInput('  ').kind, PixivInputKind.empty);
  });

  test('区分限流、超时、作品不可用和 JSON 响应异常，不额外重试', () async {
    final cases =
        <(FutureOr<ResponseBody> Function(RequestOptions), PixivFailure)>[
      ((_) => ResponseBody.fromString('', 429), PixivFailure.rateLimited),
      ((_) => ResponseBody.fromString('', 404), PixivFailure.unavailable),
      (
        (_) => ResponseBody.fromString('<html>网页</html>', 200),
        PixivFailure.invalidResponse,
      ),
      (
        (_) => ResponseBody.fromString(
              '{',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json; charset=UTF-8'],
              },
            ),
        PixivFailure.invalidResponse,
      ),
      (
        (request) => throw DioException(
              requestOptions: request,
              type: DioExceptionType.receiveTimeout,
            ),
        PixivFailure.timeout,
      ),
    ];
    for (final (reply, failure) in cases) {
      final adapter = _PixivAdapter(reply);
      await expectLater(
          _repository(adapter).loadArtwork('12'), throwsA(failure),);
      expect(adapter.requests, hasLength(1));
    }
  });

  test('取消传到底层请求，取消详情后不请求分页清单', () async {
    final started = Completer<void>();
    final response = Completer<ResponseBody>();
    final adapter = _PixivAdapter((_) {
      started.complete();
      return response.future;
    });
    final token = CancelToken();
    final repository = _repository(adapter);
    final pending = expectLater(
      repository.loadArtwork('12', cancelToken: token),
      throwsA(
          isA<DioException>().having(CancelToken.isCancel, 'cancelled', true),),
    );
    await started.future;
    token.cancel('离开阅读器');
    await adapter.cancellations.single;
    response.complete(_json(_artwork('12', 1)));
    await pending;
    expect(adapter.requests.single.uri.path, '/ajax/illust/12');
    await expectLater(
      repository.search('landscape', 1, cancelToken: token),
      throwsA(same(token.cancelError)),
    );
    expect(adapter.requests, hasLength(1));
  });

  test('总时限到达时取消传输，Dio 工厂可独立配置无 Cookie 实例', () async {
    final dio = createJmDio(followRedirects: false, userAgent: 'test');
    addTearDown(dio.close);
    expect(dio.httpClientAdapter, isA<IOHttpClientAdapter>());
    expect(dio.options.followRedirects, isFalse);
    expect(dio.options.headers['User-Agent'], 'test');

    final pending = Completer<void>();
    late CancelToken requestToken;
    await expectLater(
      withDioDeadline(const Duration(milliseconds: 1), (token) {
        requestToken = token;
        return pending.future;
      }),
      throwsA(isA<TimeoutException>()),
    );
    expect(requestToken.isCancelled, isTrue);
    pending.complete();
  });

  test('编码关键词，按 lastPage 分页，请求封面前筛掉不合格结果', () async {
    final adapter = _PixivAdapter(
      (_) => _json({
        'illustManga': {
          'data': [
            _result('12'),
            {..._result('13'), 'xRestrict': 1},
            {..._result('14'), 'sl': 4},
            _result('15')..remove('sl'),
            {..._result('16'), 'illustType': 2},
            {..._result('17'), 'isMasked': true},
            {..._result('18'), 'visibilityScope': 1},
            {..._result('19'), 'url': 'https://evil.test/19_p0.jpg'},
            {
              ..._result('20'),
              'tags': ['R-18G'],
            },
            {..._result('21'), 'url': _image('12', 0)},
            {..._result('22'), 'isUnlisted': true},
            {'isAdContainer': true},
          ],
          'lastPage': 3,
        },
      }),
    );
    final repository = _repository(adapter);
    const query = '森林 / 猫 & 風景';
    final result = await repository.search(query, 2);
    expect(result.items.map((item) => item.id), ['12']);
    expect(result.nextPage, 3);
    final request = adapter.requests.single;
    expect(request.uri.host, 'www.pixiv.net');
    expect(request.uri.pathSegments, ['ajax', 'search', 'artworks', query]);
    expect(request.uri.queryParameters, containsPair('word', query));
    expect(request.uri.queryParameters, containsPair('mode', 'safe'));
    expect(request.uri.queryParameters, containsPair('p', '2'));
    expect(request.followRedirects, isFalse);
    expect(request.headers, isNot(contains('Cookie')));
    expect((await repository.search(query, 3)).nextPage, isNull);
  });

  test('作品通过分级后按清单顺序读取单页或多页', () async {
    for (final count in [1, 3]) {
      final adapter = _PixivAdapter((request) {
        if (request.uri.path.endsWith('/pages')) {
          return _json([
            for (var index = 0; index < count; index++)
              {
                'width': 800,
                'height': 800 + index * 500,
                'urls': {'regular': _image('12', index)},
              },
          ]);
        }
        return _json({
          ..._artwork('12', count),
          'bookmarkCount': 0,
          if (count > 1) 'viewCount': 1200,
        });
      });
      final work = await _repository(adapter).loadArtwork('12');
      expect(work.title, '山与海');
      expect(work.bookmarks, 0);
      expect(work.views, count > 1 ? 1200 : null);
      expect(work.pages, hasLength(count));
      expect(work.pages.first.height, 800);
      expect(work.pages.last.image, Uri.parse(_image('12', count - 1)));
      expect(adapter.requests.map((request) => request.uri.path), [
        '/ajax/illust/12',
        '/ajax/illust/12/pages',
      ]);
    }
  });

  test('受限、缺少分级或不支持的作品不请求页面清单和图片', () async {
    final cases = <(Map<String, Object?>, PixivFailure)>[
      ({'xRestrict': 1}, PixivFailure.unavailable),
      ({'sl': 0}, PixivFailure.unavailable),
      ({'sl': null}, PixivFailure.unavailable),
      ({'isLoginOnly': true}, PixivFailure.unavailable),
      ({'locationMask': true}, PixivFailure.unavailable),
      ({'isMasked': true}, PixivFailure.unavailable),
      (
        {
          'tags': ['R-18'],
        },
        PixivFailure.unavailable
      ),
      ({'illustType': 2}, PixivFailure.unsupported),
    ];
    for (final (changes, failure) in cases) {
      final adapter =
          _PixivAdapter((_) => _json({..._artwork('12', 1), ...changes}));
      await expectLater(
        _repository(adapter).loadArtwork('12'),
        throwsA(failure),
      );
      expect(adapter.requests.single.uri.path, '/ajax/illust/12');
    }
  });

  test('图片请求只发给 Pixiv CDN，并拒绝非图片响应和重定向', () async {
    final adapter = _PixivAdapter((request) {
      if (request.uri.path.endsWith('13_p0_master1200.jpg')) {
        return ResponseBody.fromString('Not an image', 200);
      }
      if (request.uri.path.endsWith('14_p0_master1200.jpg')) {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://other.test/14_p0.jpg'],
          },
          isRedirect: true,
        );
      }
      return ResponseBody.fromBytes(
        [1, 2, 3],
        200,
        headers: {
          Headers.contentTypeHeader: ['image/jpeg'],
        },
      );
    });
    final repository = _repository(adapter);
    await expectLater(
      repository.loadImage(Uri.parse('https://other.test/12_p0.jpg')),
      throwsA(PixivFailure.image),
    );
    expect(adapter.requests, isEmpty);
    expect(await repository.loadImage(Uri.parse(_image('12', 0))), [1, 2, 3]);
    expect(
      adapter.requests.single.headers['Referer'],
      'https://www.pixiv.net/',
    );
    await expectLater(
      repository.loadImage(Uri.parse(_image('13', 0))),
      throwsA(PixivFailure.image),
    );
    await expectLater(
      repository.loadImage(Uri.parse(_image('14', 0))),
      throwsA(PixivFailure.invalidResponse),
    );
    expect(adapter.requests, hasLength(3));
    expect(
      adapter.requests.every((request) => !request.followRedirects),
      isTrue,
    );
  });

  test('图片响应声明为图片也必须包含字节', () async {
    final adapter = _PixivAdapter(
      (_) => ResponseBody.fromBytes(
        [],
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      ),
    );
    await expectLater(
      _repository(adapter).loadImage(Uri.parse(_image('12', 0))),
      throwsA(PixivFailure.image),
    );
    expect(adapter.requests, hasLength(1));
  });
}
