import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/pixiv_artwork.dart';
import '../sources/pixiv_api_client.dart';

class PixivRepository {
  const PixivRepository(this._api);

  final PixivApiClient _api;

  static final RegExp _positiveId = RegExp(r'^[1-9][0-9]*$');
  static final RegExp _restrictedTag = RegExp(
    r'(^|[\s#])(?:r|ｒ)[\s_‐‑–−ー－-]*(?:1|１)(?:8|８)(?:g|ｇ)?($|[\s#])',
    caseSensitive: false,
  );

  static bool isArtworkId(String id) => _positiveId.hasMatch(id);

  Future<PixivSearchPage> search(
    String query,
    int page, {
    CancelToken? cancelToken,
  }) async {
    final body = _body(
      await _request(
        () => _api.search(query, page, cancelToken: cancelToken),
      ),
    );
    final results = body is Map ? body['illustManga'] : null;
    final rows = results is Map ? results['data'] : null;
    final lastPage = results is Map ? results['lastPage'] : null;
    if (rows is! List || lastPage is! int || lastPage < 0) {
      throw PixivFailure.invalidResponse;
    }

    final items = <PixivSearchHit>[];
    for (final row in rows) {
      if (row is! Map ||
          !_isAllAges(row) ||
          !_isStatic(row) ||
          row['isMasked'] != false ||
          row['visibilityScope'] != 0) {
        continue;
      }
      final id = row['id'];
      final title = row['title'];
      final author = row['userName'];
      if (id is! String ||
          !isArtworkId(id) ||
          title is! String ||
          author is! String) {
        continue;
      }
      final thumbnail = _imageUri(row['url'], id, 0);
      if (thumbnail == null) continue;
      items.add(
        PixivSearchHit(
          id: id,
          title: title,
          author: author,
          thumbnail: thumbnail,
        ),
      );
    }
    return PixivSearchPage(
      items: List.unmodifiable(items),
      nextPage: page < lastPage ? page + 1 : null,
    );
  }

  Future<PixivArtwork> loadArtwork(
    String id, {
    CancelToken? cancelToken,
  }) async {
    if (!isArtworkId(id)) throw PixivFailure.unavailable;
    final detail = _body(
      await _request(
        () => _api.artwork(id, cancelToken: cancelToken),
        unavailableOnAccessError: true,
      ),
      unavailableOnRejection: true,
    );
    if (detail is! Map) throw PixivFailure.invalidResponse;
    if (!_isAllAges(detail) ||
        detail['isLoginOnly'] != false ||
        detail['locationMask'] != false ||
        (detail.containsKey('isMasked') && detail['isMasked'] != false)) {
      throw PixivFailure.unavailable;
    }
    if (!_isStatic(detail)) throw PixivFailure.unsupported;
    final title = detail['title'];
    final author = detail['userName'];
    final pageCount = detail['pageCount'];
    if (detail['id'] != id ||
        title is! String ||
        author is! String ||
        pageCount is! int ||
        pageCount < 1) {
      throw PixivFailure.invalidResponse;
    }

    final rows = _body(
      await _request(
        () => _api.pages(id, cancelToken: cancelToken),
        unavailableOnAccessError: true,
      ),
    );
    if (rows is! List || rows.length != pageCount) {
      throw PixivFailure.invalidResponse;
    }
    final pages = <PixivArtworkPage>[];
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      if (row is! Map) throw PixivFailure.invalidResponse;
      final urls = row['urls'];
      final image = urls is Map ? _imageUri(urls['regular'], id, index) : null;
      final width = row['width'];
      final height = row['height'];
      if (image == null ||
          width is! int ||
          width <= 0 ||
          height is! int ||
          height <= 0) {
        throw PixivFailure.invalidResponse;
      }
      pages.add(PixivArtworkPage(image: image, width: width, height: height));
    }
    return PixivArtwork(
      title: title,
      author: author,
      pages: List.unmodifiable(pages),
    );
  }

  Future<Uint8List> loadImage(Uri uri, {CancelToken? cancelToken}) async {
    final bytes =
        await _request(() => _api.image(uri, cancelToken: cancelToken));
    if (bytes == null) throw PixivFailure.image;
    return bytes;
  }

  static bool _isStatic(Map<dynamic, dynamic> item) =>
      item['illustType'] == 0 || item['illustType'] == 1;

  static bool _isAllAges(Map<dynamic, dynamic> item) {
    final attributes = item['restrictionAttributes'];
    return item['xRestrict'] == 0 &&
        item['sl'] == 2 &&
        item['restrict'] == 0 &&
        item['isUnlisted'] == false &&
        (attributes == null || (attributes is List && attributes.isEmpty)) &&
        _hasSafeTags(item['tags']);
  }

  static bool _hasSafeTags(Object? tags) {
    // 搜索返回标签列表，详情将标签条目包在 tags.tags 内。
    final entries = tags is Map ? tags['tags'] : tags;
    if (entries is! List) return false;
    return entries.every((entry) {
      final tag = entry is Map ? entry['tag'] : entry;
      return tag is String && !_restrictedTag.hasMatch(tag.trim());
    });
  }

  static Uri? _imageUri(Object? value, String id, int index) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !PixivApiClient.isArtworkImage(uri) ||
        uri.pathSegments.isEmpty) {
      return null;
    }
    final file = uri.pathSegments.last;
    final prefix = '${id}_p$index';
    return file.startsWith('${prefix}_') || file.startsWith('$prefix.')
        ? uri
        : null;
  }

  static Object? _body(
    Object? response, {
    bool unavailableOnRejection = false,
  }) {
    if (response is Map) {
      if (response['error'] == false && response.containsKey('body')) {
        return response['body'];
      }
      if (unavailableOnRejection && response['error'] == true) {
        throw PixivFailure.unavailable;
      }
    }
    throw PixivFailure.invalidResponse;
  }

  static Future<T> _request<T>(
    Future<T> Function() request, {
    bool unavailableOnAccessError = false,
  }) async {
    try {
      return await request();
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      final status = error.response?.statusCode;
      if (status == 429) throw PixivFailure.rateLimited;
      if (unavailableOnAccessError &&
          const {401, 403, 404, 410}.contains(status)) {
        throw PixivFailure.unavailable;
      }
      if (error.error is FormatException ||
          (status != null && status >= 300 && status < 400)) {
        throw PixivFailure.invalidResponse;
      }
      throw PixivFailure.network;
    }
  }
}
