import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/providers.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import '../../data/sources/pixiv_image_mirror.dart';

final pixivSearchProvider =
    NotifierProvider.autoDispose<PixivSearchController, PixivSearchState>(
  PixivSearchController.new,
);

final pixivArtworkProvider =
    FutureProvider.autoDispose.family<PixivArtwork, String>((ref, id) {
  final token = CancelToken();
  ref.onDispose(token.cancel);
  return ref.watch(pixivRepositoryProvider).loadArtwork(id, cancelToken: token);
});

final pixivImageProvider =
    FutureProvider.autoDispose.family<Uint8List, Uri>((ref, uri) {
  final token = CancelToken();
  ref.onDispose(token.cancel);
  return ref.watch(pixivRepositoryProvider).loadImage(uri, cancelToken: token);
});

// The home tab and discovery share the same first-page request.
final pixivFirstRankProvider = FutureProvider.autoDispose
    .family<PixivSearchPage, PixivRankPeriod>((ref, period) async {
  final level = ref.watch(settingsProvider.select((s) => s.pixivContent));
  if (!period.availableFor(level)) throw PixivFailure.unavailable;
  final token = CancelToken();
  ref.onDispose(token.cancel);
  return ref
      .watch(pixivRepositoryProvider)
      .ranking(period, 1, cancelToken: token);
});

// Warm only the small first-screen thumbnails. Visible tiles share the same
// image providers and can immediately start any requests still in the queue.
final pixivRankPreviewProvider = FutureProvider.autoDispose
    .family<void, PixivRankPeriod>((ref, period) async {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final page = await ref.watch(pixivFirstRankProvider(period).future);
  final queue = page.items
      .take(8)
      .map((item) => item.thumbnail)
      .where(PixivImageMirror.isThumbnail)
      .iterator;
  Future<void> worker() async {
    while (!disposed && queue.moveNext()) {
      final provider = pixivImageProvider(queue.current).future;
      final subscription = ref.listen(provider, (_, __) {});
      try {
        await subscription.read();
      } on PixivFailure {
        // Let the visible tile retry through a fresh provider.
      } on DioException catch (error) {
        if (!CancelToken.isCancel(error)) rethrow;
      } finally {
        subscription.close();
      }
    }
  }

  await Future.wait(
      List.generate(period == PixivRankPeriod.daily ? 8 : 2, (_) => worker()));
});

class PixivSearchState {
  const PixivSearchState({
    this.query = '',
    this.rating,
    this.period,
    this.authorId,
    this.items = const [],
    this.nextPage,
    this.loading = false,
    this.error,
  });

  final String query;
  final PixivContentLevel? rating;
  final PixivRankPeriod? period;
  final String? authorId;
  final List<PixivSearchHit> items;
  final int? nextPage;
  final bool loading;
  final PixivFailure? error;
}

class PixivSearchController extends AutoDisposeNotifier<PixivSearchState> {
  CancelToken? _active;

  @override
  PixivSearchState build() {
    ref.onDispose(() => _active?.cancel());
    return const PixivSearchState();
  }

  Future<void> discover(PixivRankPeriod period, {bool usePreview = false}) {
    final provider = pixivFirstRankProvider(period);
    if (usePreview && (state.period == period || ref.read(provider).hasError)) {
      ref.invalidate(provider);
    }
    _active?.cancel();
    return _load(PixivSearchState(period: period, nextPage: 1), 1,
        firstPage: usePreview ? ref.read(provider.future) : null);
  }

  Future<void> submit(String query, {PixivContentLevel? rating}) =>
      _start(PixivSearchState(query: query, rating: rating, nextPage: 1));

  Future<void> author(String author, String id) =>
      _start(PixivSearchState(query: author, authorId: id, nextPage: 1));

  Future<void> _start(PixivSearchState initial) {
    _active?.cancel();
    return _load(initial, 1);
  }

  Future<void> loadMore() async {
    final current = state;
    final page = current.nextPage;
    if (page == null || current.loading) return;
    await _load(current, page);
  }

  Future<void> _load(PixivSearchState previous, int pageNumber,
      {Future<PixivSearchPage>? firstPage}) async {
    final token = CancelToken();
    _active = token;
    state = PixivSearchState(
      query: previous.query,
      rating: previous.rating,
      period: previous.period,
      authorId: previous.authorId,
      items: previous.items,
      nextPage: pageNumber,
      loading: true,
    );
    try {
      final repository = ref.read(pixivRepositoryProvider);
      final page = await (firstPage ??
          switch ((previous.period, previous.authorId)) {
            (final period?, _) =>
              repository.ranking(period, pageNumber, cancelToken: token),
            (_, final author?) =>
              repository.authorWorks(author, pageNumber, cancelToken: token),
            _ => repository.search(previous.query, pageNumber,
                rating: previous.rating, cancelToken: token),
          });
      if (token.isCancelled) return;
      final seen = previous.items.map((item) => item.id).toSet();
      state = PixivSearchState(
        query: previous.query,
        rating: previous.rating,
        period: previous.period,
        authorId: previous.authorId,
        items: List.unmodifiable([
          ...previous.items,
          ...page.items.where((item) => seen.add(item.id)),
        ]),
        nextPage: page.nextPage,
      );
    } on PixivFailure catch (failure) {
      if (token.isCancelled) return;
      state = PixivSearchState(
        query: previous.query,
        rating: previous.rating,
        period: previous.period,
        authorId: previous.authorId,
        items: previous.items,
        nextPage: pageNumber,
        error: failure,
      );
    } on DioException catch (error) {
      if (!CancelToken.isCancel(error)) rethrow;
    } finally {
      if (identical(_active, token)) _active = null;
    }
  }
}
