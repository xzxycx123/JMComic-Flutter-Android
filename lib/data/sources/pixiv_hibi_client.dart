import 'package:dio/dio.dart';

import '../models/pixiv_artwork.dart';
import 'pixiv_api_client.dart';

/// Public HibiAPI-compatible endpoints shared by the two verified gateways.
class PixivHibiClient {
  const PixivHibiClient(this.api, this.base);

  static final cocomi = Uri.https('api.cocomi.eu.org', '/api/pixiv');
  static final viewer = Uri.https('api.pxve.cc', '/api/pixiv');

  static Uri? parseBase(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri;
  }

  final PixivApiClient api;
  final Uri base;

  Future<Object?> search(String query, int page, CancelToken? token) =>
      api.appApi(
        base,
        'search',
        {'word': query, 'page': '$page', 'mode': 'partial_match_for_tags'},
        cancelToken: token,
      );

  Future<Object?> ranking(
          PixivRankPeriod period, int page, CancelToken? token,) =>
      api.appApi(
        base,
        'rank',
        {'mode': period.appMode, 'page': '$page'},
        cancelToken: token,
      );

  Future<Object?> artwork(String id, CancelToken? token) =>
      api.appApi(base, 'illust', {'id': id}, cancelToken: token);

  Future<Object?> author(String id, int page, CancelToken? token) => api.appApi(
        base,
        'member_illust',
        {'id': id, 'page': '$page'},
        cancelToken: token,
      );
}
