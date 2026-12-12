import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/network/dio_factory.dart';
import '../models/pixiv_artwork.dart';
import 'pixiv_api_client.dart';

enum PixivMirrorStyle { path, byId, viewerProxy }

class PixivMirrorRoute {
  const PixivMirrorRoute(this.host, this.style, {this.label});

  final String host;
  final PixivMirrorStyle style;
  final String? label;
}

class PixivImageMirror {
  PixivImageMirror(this._api);

  static const officialHost = 'i.pximg.net';
  static const viewerHost = 'api.pxve.cc';
  static const routes = [
    PixivMirrorRoute(
      viewerHost,
      PixivMirrorStyle.viewerProxy,
      label: 'pixiv.pictures 图床',
    ),
    PixivMirrorRoute('i.pixiv.nl', PixivMirrorStyle.path),
    PixivMirrorRoute('i.pixiv.re', PixivMirrorStyle.path),
    PixivMirrorRoute('pixiv.nl', PixivMirrorStyle.byId),
    PixivMirrorRoute('pixiv.cat', PixivMirrorStyle.byId),
    PixivMirrorRoute(officialHost, PixivMirrorStyle.path),
  ];
  static final probeImage = Uri.https(
    officialHost,
    '/c/250x250_80_a2/img-master/img/2019/06/06/04/54/59/75081234_p0_square1200.jpg',
  );
  static final _file = RegExp(
    r'^([1-9][0-9]*)(?:-[a-f0-9]{32})?_p(\d+)(?:_[a-z0-9]+)?\.(?:jpe?g|png|webp|gif)$',
    caseSensitive: false,
  );

  final PixivApiClient _api;
  final _cooldown = <String, DateTime>{};
  final _thumbnailQueue = Queue<Completer<void>>();
  int _activeThumbnails = 0;

  // A screenful of tiles plus the prefetch window used to open dozens of
  // simultaneous TLS connections. Start the request deadline after admission.
  Future<Uint8List> _thumbnail(
    Uri uri,
    List<PixivMirrorRoute> routes,
    CancelToken? parent,
  ) async {
    if (parent?.cancelError case final error?) throw error;
    if (_activeThumbnails >= 8) {
      final turn = Completer<void>();
      _thumbnailQueue.addLast(turn);
      unawaited(parent?.whenCancel.then((error) {
        if (_thumbnailQueue.remove(turn)) turn.completeError(error);
      }));
      await turn.future;
    } else {
      _activeThumbnails++;
    }
    try {
      return await _loadFromMirrors(uri, routes, parent);
    } finally {
      if (_thumbnailQueue.isEmpty) {
        _activeThumbnails--;
      } else {
        _thumbnailQueue.removeFirst().complete();
      }
    }
  }

  static bool matchesPage(Uri uri, String id, int index) {
    if (uri.pathSegments.isEmpty) return false;
    final match = _file.firstMatch(uri.pathSegments.last);
    return match != null && match[1] == id && match[2] == '$index';
  }

  static bool isThumbnail(Uri uri) => uri.path.startsWith('/c/');

  static Uri? urlFor(Uri canonical, PixivMirrorRoute route) {
    if (!PixivApiClient.isArtworkImage(canonical) ||
        canonical.pathSegments.isEmpty) {
      return null;
    }
    final match = _file.firstMatch(canonical.pathSegments.last);
    final index = int.tryParse(match?.group(2) ?? '');
    if (match == null || index == null || index >= 100000) return null;
    final id = match.group(1);
    final path = switch (route.style) {
      PixivMirrorStyle.path => canonical.path,
      // /pximg redirects to another host. For resized grid images reuse the
      // Viewer API connection and proxy only a fixed Pixiv CDN path.
      PixivMirrorStyle.viewerProxy => isThumbnail(canonical)
          ? '/proxy/https://$officialHost${canonical.path}'
          : '/pximg${canonical.path}',
      PixivMirrorStyle.byId =>
        index == 0 ? '/$id.jpg' : '/$id-${index + 1}.jpg',
    };
    return Uri.https(route.host, path);
  }

  Future<Uint8List> load(
    Uri canonical, {
    required String preferredHost,
    bool mirrorsOnly = false,
    CancelToken? cancelToken,
  }) async {
    final thumbnail = isThumbnail(canonical);
    // Short links serve full originals, even for a grid tile.
    final hosts = <String>{
      if (!mirrorsOnly) preferredHost,
      if (mirrorsOnly || preferredHost != officialHost)
        if (thumbnail) ...[
          viewerHost,
          'i.pixiv.nl',
          'i.pixiv.re',
          if (!mirrorsOnly) officialHost,
        ] else if (mirrorsOnly) ...[
          'i.pixiv.re',
          'pixiv.nl',
          viewerHost,
          'i.pixiv.nl',
          'pixiv.cat',
        ] else
          ...routes.map((route) => route.host),
    };
    final order = [
      for (final host in hosts)
        for (final route in routes)
          if (route.host == host &&
              (!thumbnail || route.style != PixivMirrorStyle.byId))
            route,
    ];
    final now = DateTime.now();
    final ready = order
        .where((route) => !(_cooldown[route.host]?.isAfter(now) ?? false))
        .toList();
    final candidates = [
      ...ready,
      if (ready.length < 2) ...order.where((r) => !ready.contains(r)),
    ];
    return thumbnail
        ? _thumbnail(canonical, candidates, cancelToken)
        : _loadFromMirrors(canonical, candidates, cancelToken);
  }

  // Give the resized image a head start. If it stalls, try a second host
  // without waiting for the first one's timeout. Only the winner is cached.
  Future<Uint8List> _loadFromMirrors(
    Uri canonical,
    List<PixivMirrorRoute> candidates,
    CancelToken? parent,
  ) async {
    if (parent?.cancelError case final error?) throw error;
    final token = CancelToken();
    final result = Completer<Uint8List>();
    final thumbnail = isThumbnail(canonical);
    var next = 0;
    var active = 0;
    var retried = false;
    Timer? hedge;
    if (parent != null) {
      unawaited(parent.whenCancel.then((error) {
        if (!result.isCompleted) result.completeError(error);
      }));
    }

    Future<void> attempt() async {
      if (result.isCompleted || next == candidates.length) return;
      final route = candidates[next++];
      active++;
      try {
        final bytes = await _fetch(
          canonical,
          route,
          token,
          Duration(seconds: thumbnail ? 6 : 10),
        );
        if (!result.isCompleted) {
          _cooldown.remove(route.host);
          result.complete(bytes);
        }
      } catch (error, stack) {
        if (result.isCompleted || token.isCancelled) return;
        if (error is! DioException &&
            error is! TimeoutException &&
            error is! FormatException) {
          result.completeError(error, stack);
          return;
        }
        // Retry one transient failure on a resized route. Never queue a
        // second request for an access denial, rate limit or missing image.
        if (thumbnail &&
            !retried &&
            route.style == PixivMirrorStyle.path &&
            (error is TimeoutException ||
                (error is DioException &&
                    (error.isTimeout ||
                        error.type == DioExceptionType.connectionError)))) {
          retried = true;
          candidates.add(route);
        }
        // A missing work says nothing about the rest of the host.
        if (error is! DioException || error.response?.statusCode != 404) {
          _cooldown[route.host] =
              DateTime.now().add(const Duration(seconds: 15));
        }
      } finally {
        active--;
        if (!result.isCompleted) {
          if (next < candidates.length) {
            unawaited(attempt());
          } else if (active == 0) {
            result.completeError(PixivFailure.image);
          }
        }
      }
    }

    try {
      hedge = Timer(Duration(milliseconds: thumbnail ? 180 : 350), attempt);
      unawaited(attempt());
      return await result.future;
    } finally {
      hedge?.cancel();
      token.cancel();
    }
  }

  Future<List<PixivProbeResult>> probe({CancelToken? cancelToken}) =>
      Future.wait(
        routes.map((route) async {
          final timer = Stopwatch()..start();
          final label = route.label ?? route.host;
          try {
            await _fetch(
              probeImage,
              route,
              cancelToken,
              const Duration(seconds: 10),
            );
            _cooldown.remove(route.host);
            return PixivProbeResult(label, timer.elapsed, host: route.host);
          } on DioException catch (error) {
            if (CancelToken.isCancel(error)) rethrow;
            return PixivProbeResult(
              label,
              timer.elapsed,
              failure: error.isTimeout
                  ? '超时'
                  : error.response?.statusCode == null
                      ? '连接失败'
                      : 'HTTP ${error.response!.statusCode}',
            );
          } on TimeoutException {
            return PixivProbeResult(label, timer.elapsed, failure: '超时');
          } on FormatException catch (error) {
            return PixivProbeResult(
              label,
              timer.elapsed,
              failure: error.message,
            );
          }
        }),
      );

  Future<Uint8List> _fetch(
    Uri canonical,
    PixivMirrorRoute route,
    CancelToken? token,
    Duration budget,
  ) {
    final uri = urlFor(canonical, route);
    if (uri == null) throw const FormatException('图片地址无效');
    return _api.mirrorImage(
      uri,
      origin: route.style == PixivMirrorStyle.viewerProxy
          ? 'https://pixiv.pictures'
          : 'https://www.pixiv.net',
      allowsRedirect: (target) {
        if (target.scheme != 'https' ||
            target.userInfo.isNotEmpty ||
            target.hasPort ||
            target.hasQuery ||
            target.hasFragment) {
          return false;
        }
        return switch (route.style) {
          PixivMirrorStyle.viewerProxy =>
            target.host == 'i.pixiv.re' && target.path == canonical.path,
          PixivMirrorStyle.byId => target.host == route.host &&
              target.path ==
                  uri.path.replaceFirst(RegExp(r'\.jpg$'), '-1.jpg') &&
              !uri.path.contains('-'),
          PixivMirrorStyle.path => false,
        };
      },
      budget: budget,
      cancelToken: token,
    );
  }
}
