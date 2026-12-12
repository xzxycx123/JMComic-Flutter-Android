import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/network/dio_factory.dart';
import '../local/pixiv_image_cache.dart';
import '../local/pixiv_list_cache.dart';
import '../models/pixiv_artwork.dart';
import '../sources/pixiv_api_client.dart';
import '../sources/pixiv_hibi_client.dart';
import '../sources/pixiv_image_mirror.dart';

class PixivRepository {
  const PixivRepository(
    this._api, {
    this.source = PixivApiSource.official,
    this.customBase,
    this.mirror,
    this.preferredImageHost = '',
    this.metadataCooldown,
    this.recentArtworks,
    this.cache,
    this.listCache,
    this.preferOfficial = false,
    this.content = PixivContentLevel.allAges,
  });

  final PixivApiClient _api;
  final PixivApiSource source;
  final Uri? customBase;
  final PixivImageMirror? mirror;
  final String preferredImageHost;
  final Map<Uri, DateTime>? metadataCooldown;
  // Scoped to one source and one verified content setting by the provider.
  final Map<String, (DateTime, PixivArtwork)>? recentArtworks;
  final PixivImageCache? cache;
  final PixivListCache? listCache;
  final bool preferOfficial;
  final PixivContentLevel content;
  bool get _viewerOnly => content != PixivContentLevel.allAges;

  static final RegExp _positiveId = RegExp(r'^[1-9][0-9]*$');
  static final RegExp _restrictedTag = RegExp(
    r'r[\s_‐‑–—―−ーｰ-]*1[\s_‐‑–—―−ーｰ-]*8|18禁|nsfw|成人向[け]?',
    caseSensitive: false,
  );

  static bool isArtworkId(String id) => _positiveId.hasMatch(id);

  List<Uri> get _domestic => {
        if (customBase case final base?) base,
        PixivHibiClient.cocomi,
        PixivHibiClient.viewer,
      }.toList();

  static final _official = Uri.https('www.pixiv.net', '');

  Future<T> _withMetadata<T>(
    Future<T> Function(CancelToken) official,
    Future<T> Function(PixivHibiClient, CancelToken) gateway,
    CancelToken? token,
  ) async {
    final order = switch (_viewerOnly ? PixivApiSource.pictures : source) {
      PixivApiSource.auto =>
        preferOfficial ? [_official, ..._domestic] : [..._domestic, _official],
      PixivApiSource.domestic => _domestic,
      PixivApiSource.official => [_official],
      PixivApiSource.pictures => [PixivHibiClient.viewer],
    };
    final now = DateTime.now();
    final ready = order
        .where((route) => !(metadataCooldown?[route]?.isAfter(now) ?? false))
        .toList();
    if (token?.cancelError case final error?) throw error;
    final routes = ready.isEmpty ? order : ready;
    final requests = CancelToken();
    final result = Completer<T>();
    var next = 0;
    var active = 0;
    Timer? hedge;
    unawaited(token?.whenCancel.then((error) {
      if (!result.isCompleted) result.completeError(error);
    }));

    Future<void> attempt() async {
      if (result.isCompleted || next == routes.length) return;
      hedge?.cancel();
      final route = routes[next++];
      active++;
      if (next < routes.length) {
        // Web rankings require individual detail checks. Give the compact
        // gateway responses more time before starting that fan-out.
        hedge = Timer(
          Duration(milliseconds: routes[next] == _official ? 1500 : 160),
          attempt,
        );
      }
      try {
        final value = await (route == _official
            ? official(requests)
            : gateway(PixivHibiClient(_api, route), requests));
        if (result.isCompleted) return;
        metadataCooldown?.remove(route);
        result.complete(value);
      } catch (error, stack) {
        if (result.isCompleted) return;
        if (error is! PixivFailure ||
            error == PixivFailure.unavailable ||
            error == PixivFailure.unsupported) {
          result.completeError(error, stack);
          return;
        }
        metadataCooldown?[route] =
            DateTime.now().add(const Duration(seconds: 45));
        if (next < routes.length) {
          unawaited(attempt());
        } else if (active == 1) {
          result.completeError(error, stack);
        }
      } finally {
        active--;
      }
    }

    try {
      unawaited(attempt());
      return await result.future;
    } finally {
      hedge?.cancel();
      requests.cancel();
    }
  }

  Future<List<PixivProbeResult>> probeMetadata({CancelToken? cancelToken}) =>
      Future.wait(
        {
          for (final route in _domestic) route: '国内直连 · ${route.host}',
          _official: 'Pixiv 官网',
          PixivHibiClient.viewer: 'pixiv.pictures',
        }.entries.map((entry) async {
          const sample = '75081234';
          final timer = Stopwatch()..start();
          try {
            if (entry.key == _official) {
              await _webDetail(sample, cancelToken);
            } else {
              await _loadAppArtwork(
                PixivHibiClient(_api, entry.key),
                sample,
                cancelToken,
              );
            }
            metadataCooldown?.remove(entry.key);
            return PixivProbeResult(entry.value, timer.elapsed);
          } on PixivFailure catch (error) {
            return PixivProbeResult(
              entry.value,
              timer.elapsed,
              failure: error.message,
            );
          }
        }),
      );

  Future<PixivSearchPage> ranking(
    PixivRankPeriod period,
    int page, {
    CancelToken? cancelToken,
  }) async {
    if (!period.availableFor(content)) throw PixivFailure.unavailable;
    if (cancelToken?.cancelError case final error?) throw error;
    final snapshot = page == 1 ? listCache : null;
    final saved = snapshot?.restore(period);
    if (saved != null && saved['illusts'] is List) {
      // Reapply the same visibility, rating and image checks as a live reply.
      final restored = _appList(saved, page);
      if (restored.items.isNotEmpty) return restored;
    }
    return _withMetadata(
      (token) => _rankWeb(period, page, token),
      (client, token) async {
        final response =
            await _request(() => client.ranking(period, page, token));
        final valid = snapshot == null ? null : <Map>[];
        final result = _appList(response, page, accepted: valid);
        if (snapshot != null && valid!.isNotEmpty && !token.isCancelled) {
          unawaited(snapshot.save(period, valid, result.nextPage != null));
        }
        return result;
      },
      cancelToken,
    );
  }

  Future<PixivSearchPage> authorWorks(
    String id,
    int page, {
    CancelToken? cancelToken,
  }) {
    if (!isArtworkId(id)) throw PixivFailure.unavailable;
    return _withMetadata(
      (token) async {
        final body = _body(
          await _request(
            () => _api.author(id, cancelToken: token),
          ),
        );
        if (body is! Map) throw PixivFailure.invalidResponse;
        final rows = [
          for (final group in [body['illusts'], body['manga']])
            if (group is Map) ...group.values,
        ];
        return PixivSearchPage(
          items: _webHits(rows).where((hit) => hit.authorId == id).toList(),
          nextPage: null,
        );
      },
      (client, token) async {
        final result = _appList(
          await _request(() => client.author(id, page, token)),
          page,
        );
        return PixivSearchPage(
          items: result.items.where((hit) => hit.authorId == id).toList(),
          nextPage: result.nextPage,
        );
      },
      cancelToken,
    );
  }

  Future<PixivSearchPage> _rankWeb(
    PixivRankPeriod period,
    int page,
    CancelToken? token,
  ) async {
    final response = await _request(
      () => _api.ranking(period, page, cancelToken: token),
    );
    final rows = response is Map ? response['contents'] : null;
    if (response is! Map || rows is! List) throw PixivFailure.invalidResponse;
    // The legacy ranking does not expose xRestrict or sl. Verify both using
    // detail metadata before displaying any of its thumbnails.
    final candidates = rows
        .whereType<Map>()
        .where((row) {
          final rating = row['illust_content_type'];
          return row['is_masked'] == false &&
              rating is Map &&
              rating['sexual'] == 0 &&
              rating['grotesque'] == false &&
              rating['violent'] == false &&
              _hasSafeTags(row['tags']);
        })
        .take(16)
        .toList();
    final items = <PixivSearchHit>[];
    for (var start = 0; start < candidates.length; start += 4) {
      final batch = await Future.wait(
        candidates.skip(start).take(4).map(
          (row) async {
            final id = _id(row['illust_id']);
            if (id == null) return null;
            final thumbnail = _imageUri(row['url'], id, 0);
            if (thumbnail == null) return null;
            try {
              final detail = await _webDetail(id, token);
              return PixivSearchHit(
                id: id,
                title: detail['title'] as String,
                author: detail['userName'] as String,
                thumbnail: thumbnail,
                tags: _tags(detail['tags']),
                type: _type(detail['illustType'])!,
                pageCount: detail['pageCount'] as int,
                bookmarks: _positive(detail['bookmarkCount']),
                authorId: _id(detail['userId']),
              );
            } on PixivFailure catch (error) {
              if (error == PixivFailure.unavailable ||
                  error == PixivFailure.unsupported) {
                return null;
              }
              rethrow;
            }
          },
        ),
      );
      items.addAll(batch.whereType<PixivSearchHit>());
    }
    final next = _positive(response['next']);
    return PixivSearchPage(
      items: List.unmodifiable(items),
      nextPage: next != null && next > page ? next : null,
    );
  }

  PixivSearchPage _appList(Object? response, int page, {List<Map>? accepted}) {
    final rows = response is Map ? response['illusts'] : null;
    if (response is! Map || rows is! List) throw PixivFailure.invalidResponse;
    final items = <PixivSearchHit>[];
    for (final row in rows.whereType<Map>()) {
      if (!_matchesContent(row)) continue;
      final id = _id(row['id']);
      final type = _type(row['type']);
      final title = row['title'];
      final user = row['user'];
      if (id == null || type == null || title is! String || user is! Map) {
        continue;
      }
      final urls = row['image_urls'];
      final thumbnail = urls is Map
          ? _imageUri(urls['square_medium'], id, 0) ??
              _imageUri(urls['medium'], id, 0)
          : null;
      final author = user['name'];
      if (thumbnail == null || author is! String) continue;
      accepted?.add(row);
      // Viewer includes the full page manifest in many list responses. Avoid
      // another round trip to /illust, which can fail for a valid list item.
      final recent = recentArtworks;
      if (_viewerOnly && recent != null) {
        recent.remove(id);
        try {
          final artwork = _appArtwork(row, id, cover: thumbnail);
          if (artwork.pages.every((p) => p.original != null)) {
            recent[id] = (DateTime.now(), artwork);
            while (recent.length > 120) {
              recent.remove(recent.keys.first);
            }
          }
        } on PixivFailure {
          // Partial rows still get a full detail request when opened.
        }
      }
      items.add(
        PixivSearchHit(
          id: id,
          title: title,
          author: author,
          thumbnail: thumbnail,
          tags: _tags(row['tags']),
          type: type,
          rating: PixivContentLevel.values[row['x_restrict'] as int],
          pageCount: _positive(row['page_count']) ?? 1,
          bookmarks: _positive(row['total_bookmarks']),
          authorId: _id(user['id']),
        ),
      );
    }
    return PixivSearchPage(
      items: List.unmodifiable(items),
      // Pagination URLs are only a signal. Always build the next request on
      // the selected base instead of following a URL sent by the gateway.
      nextPage: response['next_url'] is String &&
              (response['next_url'] as String).isNotEmpty
          ? page + 1
          : null,
    );
  }

  Future<PixivSearchPage> search(
    String query,
    int page, {
    PixivContentLevel? rating,
    CancelToken? cancelToken,
  }) async {
    if (rating != null && rating.index > content.index) {
      throw PixivFailure.unavailable;
    }
    if (cancelToken?.cancelError case final error?) throw error;
    final recent = page == 1 ? listCache : null;
    final cached = recent?.search(query, rating);
    if (cached != null) return cached;
    // Tag hints improve recall on sparse pages. Only the validated rating
    // returned by the API determines whether the item can be displayed.
    final word = switch (rating) {
      PixivContentLevel.r18 => '$query R-18',
      PixivContentLevel.r18g => '$query R-18G',
      PixivContentLevel.allAges => '$query -R-18 -R-18G',
      null => query,
    };
    final result = await _withMetadata(
      (token) => _searchWeb(query, page, token),
      (client, token) async => _appList(
        await _request(() => client.search(word, page, token)),
        page,
      ),
      cancelToken,
    );
    final filtered = rating == null
        ? result
        : PixivSearchPage(
            items: List.unmodifiable(
                result.items.where((hit) => hit.rating == rating)),
            nextPage: result.nextPage,
          );
    recent?.remember(query, rating, filtered);
    return filtered;
  }

  Future<PixivSearchPage> _searchWeb(
    String query,
    int page,
    CancelToken? cancelToken,
  ) async {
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

    return PixivSearchPage(
      items: _webHits(rows),
      nextPage: page < lastPage ? page + 1 : null,
    );
  }

  static List<PixivSearchHit> _webHits(List rows) {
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
          tags: _tags(row['tags']),
          pageCount: _positive(row['pageCount']) ?? 1,
          type: _type(row['illustType'])!,
          bookmarks: _positive(row['bookmarkCount']),
          authorId: _id(row['userId']),
        ),
      );
    }
    return List.unmodifiable(items);
  }

  Future<PixivArtwork> loadArtwork(
    String id, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.cancelError case final error?) throw error;
    final recent = recentArtworks?[id];
    if (_viewerOnly &&
        recent != null &&
        recent.$2.rating.index <= content.index &&
        DateTime.now().difference(recent.$1) < const Duration(minutes: 3)) {
      return recent.$2;
    }
    return _withMetadata(
      (token) => _loadWebArtwork(id, token),
      (client, token) => _loadAppArtwork(client, id, token),
      cancelToken,
    );
  }

  Future<Map> _webDetail(String id, CancelToken? cancelToken) async {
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
    return detail;
  }

  Future<PixivArtwork> _loadWebArtwork(
    String id,
    CancelToken? cancelToken,
  ) async {
    final detail = await _webDetail(id, cancelToken);
    final pageCount = detail['pageCount'];
    final rows = _body(
      await _request(
        () => _api.pages(id, cancelToken: cancelToken),
        unavailableOnAccessError: true,
      ),
      unavailableOnRejection: true,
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
      pages.add(
        PixivArtworkPage(
          image: image,
          width: width,
          height: height,
          thumbnail: _imageUri(urls['small'] ?? urls['thumb_mini'], id, index),
          original: _imageUri(urls['original'], id, index),
        ),
      );
    }
    return PixivArtwork(
      title: detail['title'] as String,
      author: detail['userName'] as String,
      pages: List.unmodifiable(pages),
      tags: _tags(detail['tags']),
      authorId: _id(detail['userId']),
      bookmarks: _count(detail['bookmarkCount']),
      views: _count(detail['viewCount']),
    );
  }

  Future<PixivArtwork> _loadAppArtwork(
    PixivHibiClient client,
    String id,
    CancelToken? token,
  ) async {
    if (!isArtworkId(id)) throw PixivFailure.unavailable;
    final response = await _request(
      () => client.artwork(id, token),
      unavailableOnAccessError: true,
    );
    final detail = response is Map ? response['illust'] : null;
    if (detail is! Map) throw PixivFailure.invalidResponse;
    return _appArtwork(detail, id);
  }

  PixivArtwork _appArtwork(Map detail, String id, {Uri? cover}) {
    if (!_matchesContent(detail)) throw PixivFailure.unavailable;
    if (_type(detail['type']) == null) throw PixivFailure.unsupported;
    final count = _positive(detail['page_count']);
    final user = detail['user'];
    final title = detail['title'];
    final author = user is Map ? user['name'] : null;
    final width = _positive(detail['width']);
    final height = _positive(detail['height']);
    if (_id(detail['id']) != id ||
        count == null ||
        title is! String ||
        author is! String ||
        width == null ||
        height == null) {
      throw PixivFailure.invalidResponse;
    }
    final meta = detail['meta_pages'];
    if (count > 1 && (meta is! List || meta.length != count)) {
      throw PixivFailure.invalidResponse;
    }
    final single = detail['meta_single_page'];
    final pages = <PixivArtworkPage>[];
    for (var index = 0; index < count; index++) {
      final row = count == 1 ? detail : (meta as List)[index];
      final urls = row is Map ? row['image_urls'] : null;
      if (urls is! Map) throw PixivFailure.invalidResponse;
      final original = _imageUri(
        count == 1 && single is Map
            ? single['original_image_url']
            : urls['original'],
        id,
        index,
      );
      final image = _imageUri(urls['large'], id, index) ?? original;
      if (image == null) throw PixivFailure.invalidResponse;
      pages.add(
        PixivArtworkPage(
          image: image,
          width: _positive(row['width']) ?? width,
          height: _positive(row['height']) ?? height,
          thumbnail: _imageUri(urls['medium'], id, index),
          original: original,
        ),
      );
    }
    return PixivArtwork(
      title: title,
      author: author,
      cover: cover,
      pages: List.unmodifiable(pages),
      tags: _tags(detail['tags']),
      authorId: user is Map ? _id(user['id']) : null,
      rating: PixivContentLevel.values[detail['x_restrict'] as int],
      bookmarks: _count(detail['total_bookmarks']),
      views: _count(detail['total_view']),
    );
  }

  static int? _count(Object? value) =>
      value is int && value >= 0 ? value : null;

  Future<Uint8List> loadImage(Uri uri, {CancelToken? cancelToken}) async {
    if (!PixivApiClient.isArtworkImage(uri)) throw PixivFailure.image;
    Future<Uint8List> download() => _loadImage(uri, cancelToken);
    final bytes = await (cache?.load(uri, download) ?? download());
    if (cancelToken?.cancelError case final error?) throw error;
    return bytes;
  }

  Future<Uint8List> _loadImage(Uri uri, CancelToken? cancelToken) async {
    if (mirror case final mirror?) {
      return mirror.load(
        uri,
        preferredHost: preferredImageHost,
        mirrorsOnly: _viewerOnly,
        cancelToken: cancelToken,
      );
    }
    if (_viewerOnly) throw PixivFailure.image;
    final bytes = await _request(
      () => _api.image(uri, cancelToken: cancelToken),
      networkFailure: PixivFailure.image,
    );
    if (bytes == null) throw PixivFailure.image;
    return bytes;
  }

  static bool _isStatic(Map<dynamic, dynamic> item) =>
      item['illustType'] == 0 || item['illustType'] == 1;

  static PixivArtworkType? _type(Object? value) => switch (value) {
        0 || 'illust' => PixivArtworkType.illustration,
        1 || 'manga' => PixivArtworkType.manga,
        _ => null,
      };

  static String? _id(Object? value) {
    final text = value is int ? '$value' : value;
    return text is String && isArtworkId(text) ? text : null;
  }

  static int? _positive(Object? value) =>
      value is int && value > 0 ? value : null;

  bool _matchesContent(Map item) =>
      item['restrict'] == 0 &&
      item['visible'] == true &&
      item['is_muted'] == false &&
      (item['is_unlisted'] == null || item['is_unlisted'] == false) &&
      (item['is_masked'] == null || item['is_masked'] == false) &&
      (item['is_login_only'] == null || item['is_login_only'] == false) &&
      (item['location_mask'] == null || item['location_mask'] == false) &&
      item['x_restrict'] is int &&
      _allowedAttributes(item) &&
      switch (item['x_restrict']) {
        0 => item['sanity_level'] == 2 && _hasSafeTags(item['tags']),
        1 => _viewerOnly && item['tags'] is List,
        2 => content == PixivContentLevel.r18g && item['tags'] is List,
        _ => false,
      };

  bool _allowedAttributes(Map item) {
    final attributes = item['restriction_attributes'];
    if (_noRestrictions(attributes)) return true;
    // Viewer marks rated works with this flag even after verification.
    // Never ignore other visibility restrictions or unknown flags.
    return _viewerOnly &&
        (item['x_restrict'] == 1 || item['x_restrict'] == 2) &&
        attributes is List &&
        attributes.every((flag) => flag == 'restricted_mode');
  }

  static bool _isAllAges(Map<dynamic, dynamic> item) {
    final attributes = item['restrictionAttributes'];
    return item['xRestrict'] == 0 &&
        item['sl'] == 2 &&
        item['restrict'] == 0 &&
        item['isUnlisted'] == false &&
        _noRestrictions(attributes) &&
        _hasSafeTags(item['tags']);
  }

  static bool _noRestrictions(Object? attributes) =>
      attributes == null || (attributes is List && attributes.isEmpty);

  static Object? _tagEntries(Object? tags) => tags is Map ? tags['tags'] : tags;

  static String? _tag(Object? entry) {
    final value = entry is Map ? entry['tag'] ?? entry['name'] : entry;
    return value is String ? value.trim() : null;
  }

  static List<String> _tags(Object? tags) {
    final entries = _tagEntries(tags);
    return entries is List
        ? List.unmodifiable(entries.map(_tag).whereType<String>())
        : const [];
  }

  static bool _hasSafeTags(Object? tags) {
    final entries = _tagEntries(tags);
    if (entries is! List) return false;
    return entries.every((entry) {
      final tag = _tag(entry);
      final translated = entry is Map ? entry['translated_name'] : null;
      return tag != null &&
          !_isRestrictedTag(tag) &&
          (translated is! String || !_isRestrictedTag(translated));
    });
  }

  static bool _isRestrictedTag(String tag) {
    final normalized = String.fromCharCodes(
      tag.runes.map(
        (code) => code >= 0xff01 && code <= 0xff5e ? code - 0xfee0 : code,
      ),
    );
    return _restrictedTag.hasMatch(normalized);
  }

  static Uri? _imageUri(Object? value, String id, int index) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !PixivApiClient.isArtworkImage(uri) ||
        uri.pathSegments.isEmpty) {
      return null;
    }
    return PixivImageMirror.matchesPage(uri, id, index) ? uri : null;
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
    PixivFailure networkFailure = PixivFailure.network,
  }) async {
    try {
      return await request();
    } on TimeoutException {
      throw PixivFailure.timeout;
    } on FormatException {
      throw PixivFailure.invalidResponse;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (error.isTimeout) throw PixivFailure.timeout;
      final status = error.response?.statusCode;
      if (status == 429) throw PixivFailure.rateLimited;
      if (unavailableOnAccessError && (status == 401 || status == 403)) {
        throw PixivFailure.accessDenied;
      }
      if (unavailableOnAccessError && (status == 404 || status == 410)) {
        throw PixivFailure.unavailable;
      }
      if (error.error is FormatException ||
          (status != null && status >= 300 && status < 400)) {
        throw PixivFailure.invalidResponse;
      }
      throw networkFailure;
    }
  }
}
