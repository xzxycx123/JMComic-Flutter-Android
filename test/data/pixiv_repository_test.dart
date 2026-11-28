import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';
import 'package:jm_comic/data/repositories/pixiv_repository.dart';
import 'package:jm_comic/data/sources/pixiv_api_client.dart';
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

class _PixivAdapter implements HttpClientAdapter {
  _PixivAdapter(this.reply);

  final ResponseBody Function(RequestOptions request) reply;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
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
      '0',
    ]) {
      expect(resolvePixivInput(input).kind, PixivInputKind.invalid);
    }
    expect(resolvePixivInput('  ').kind, PixivInputKind.empty);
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
        return _json(_artwork('12', count));
      });
      final work = await _repository(adapter).loadArtwork('12');
      expect(work.title, '山与海');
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
}
