import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/network/dio_factory.dart';
import '../models/pixiv_artwork.dart';

class PixivApiClient {
  const PixivApiClient(this._dio);

  final Dio _dio;

  static const String _host = 'www.pixiv.net';
  static const String _imageHost = 'i.pximg.net';
  static const String _referer = 'https://www.pixiv.net/';
  static const _requestBudget = Duration(seconds: 12);
  static const _imageBudget = Duration(seconds: 16);

  static bool isArtworkImage(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == _imageHost &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      !uri.hasFragment;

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

  Future<Object?> author(String id, {CancelToken? cancelToken}) =>
      _get(['ajax', 'user', id, 'profile', 'top'], cancelToken: cancelToken);

  Future<Object?> ranking(
    PixivRankPeriod period,
    int page, {
    CancelToken? cancelToken,
  }) =>
      _get(
        ['ranking.php'],
        query: {'mode': period.webMode, 'format': 'json', 'p': '$page'},
        cancelToken: cancelToken,
      );

  Future<Object?> appApi(
    Uri base,
    String endpoint,
    Map<String, String> query, {
    CancelToken? cancelToken,
  }) =>
      _json(
        base.replace(
          pathSegments: [
            ...base.pathSegments.where((part) => part.isNotEmpty),
            endpoint,
          ],
          queryParameters: query,
        ),
        'https://pixiv.pictures',
        cancelToken,
      );

  Future<Object?> pages(String id, {CancelToken? cancelToken}) =>
      _get(['ajax', 'illust', id, 'pages'], cancelToken: cancelToken);

  Future<Object?> _get(
    List<String> path, {
    Map<String, String>? query,
    CancelToken? cancelToken,
  }) =>
      _json(
        Uri.https(_host, '').replace(
          pathSegments: path,
          queryParameters: query,
        ),
        'https://www.pixiv.net',
        cancelToken,
      );

  Future<Object?> _json(
    Uri uri,
    String origin,
    CancelToken? cancelToken,
  ) async {
    final response = await _getWithin<String>(
      uri,
      cancelToken: cancelToken,
      budget: _requestBudget,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          Headers.acceptHeader: 'application/json',
          'Referer': '$origin/',
          'Origin': origin,
        },
      ),
    );
    final type = _contentType(response);
    if (type != 'application/json' &&
        !(type.startsWith('application/') && type.endsWith('+json'))) {
      throw const FormatException('Pixiv API returned a non-JSON response');
    }
    final data = response.data;
    if (data == null || data.isEmpty) {
      throw const FormatException('Pixiv API returned an empty response');
    }
    return jsonDecode(data);
  }

  Future<Uint8List?> image(Uri uri, {CancelToken? cancelToken}) async {
    if (!isArtworkImage(uri)) return null;
    final response = await _getWithin<List<int>>(
      uri,
      cancelToken: cancelToken,
      budget: _imageBudget,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          Headers.acceptHeader: _imageTypes.join(','),
          'Referer': _referer,
        },
      ),
    );
    final bytes = response.data;
    if (bytes == null ||
        bytes.isEmpty ||
        !_imageTypes.contains(_contentType(response))) {
      return null;
    }
    return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  }

  static const _imageTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
  };

  Future<Uint8List> mirrorImage(
    Uri uri, {
    required String origin,
    required bool Function(Uri) allowsRedirect,
    CancelToken? cancelToken,
    Duration budget = const Duration(seconds: 8),
  }) =>
      withDioDeadline(
        budget,
        (token) async {
          var current = uri;
          for (var hop = 0; hop <= 3; hop++) {
            final response = await _dio.getUri<List<int>>(
              current,
              cancelToken: token,
              options: Options(
                followRedirects: false,
                responseType: ResponseType.bytes,
                validateStatus: (status) => status != null && status < 400,
                headers: {
                  'Accept': _imageTypes.join(','),
                  'Origin': origin,
                  'Referer': '$origin/',
                },
              ),
            );
            if (response.statusCode == 200) {
              final bytes = response.data;
              if (bytes == null ||
                  bytes.isEmpty ||
                  !_imageTypes.contains(_contentType(response))) {
                throw const FormatException('响应内容不是图片');
              }
              return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
            }
            final location = response.headers.value('location');
            final target = location == null ? null : current.resolve(location);
            if (target == null || !allowsRedirect(target)) break;
            current = target;
          }
          throw const FormatException('图片重定向无效');
        },
        cancelToken: cancelToken,
      );

  static String _contentType(Response<dynamic> response) =>
      (response.headers.value(Headers.contentTypeHeader) ?? '')
          .split(';')
          .first
          .trim()
          .toLowerCase();

  Future<Response<T>> _getWithin<T>(
    Uri uri, {
    required Duration budget,
    required Options options,
    CancelToken? cancelToken,
  }) =>
      withDioDeadline(
        budget,
        (token) => _dio.getUri<T>(
          uri,
          cancelToken: token,
          options: options.copyWith(
            followRedirects: false,
            receiveDataWhenStatusError: false,
          ),
        ),
        cancelToken: cancelToken,
      );
}
