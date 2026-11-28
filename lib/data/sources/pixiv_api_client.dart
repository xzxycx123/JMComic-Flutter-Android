import 'dart:typed_data';

import 'package:dio/dio.dart';

class PixivApiClient {
  const PixivApiClient(this._dio);

  final Dio _dio;

  static const String _host = 'www.pixiv.net';
  static const String _imageHost = 'i.pximg.net';
  static const String _referer = 'https://www.pixiv.net/';

  static bool isArtworkImage(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == _imageHost &&
      uri.userInfo.isEmpty &&
      !uri.hasPort;

  Future<Object?> search(
    String query,
    int page, {
    CancelToken? cancelToken,
  }) =>
      _get(
        ['ajax', 'search', 'artworks', query],
        query: {
          'word': query,
          'p': '$page',
          'mode': 'safe',
          'order': 'date_d',
          'type': 'all',
          's_mode': 's_tag',
        },
        cancelToken: cancelToken,
      );

  Future<Object?> artwork(String id, {CancelToken? cancelToken}) =>
      _get(['ajax', 'illust', id], cancelToken: cancelToken);

  Future<Object?> pages(String id, {CancelToken? cancelToken}) =>
      _get(['ajax', 'illust', id, 'pages'], cancelToken: cancelToken);

  Future<Object?> _get(
    List<String> path, {
    Map<String, String>? query,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.getUri<dynamic>(
      Uri(
        scheme: 'https',
        host: _host,
        pathSegments: path,
        queryParameters: query,
      ),
      cancelToken: cancelToken,
      options: Options(
        followRedirects: false,
        headers: {
          Headers.acceptHeader: 'application/json',
          'Referer': _referer,
        },
      ),
    );
    return response.data;
  }

  Future<Uint8List?> image(Uri uri, {CancelToken? cancelToken}) async {
    if (!isArtworkImage(uri)) return null;
    final response = await _dio.getUri<Uint8List>(
      uri,
      cancelToken: cancelToken,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.bytes,
        headers: {
          Headers.acceptHeader: 'image/jpeg,image/png,image/webp',
          'Referer': _referer,
        },
      ),
    );
    final type = response.headers
        .value(Headers.contentTypeHeader)
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final bytes = response.data;
    if (bytes == null ||
        bytes.isEmpty ||
        !const {'image/jpeg', 'image/png', 'image/webp'}.contains(type)) {
      return null;
    }
    return bytes;
  }
}
