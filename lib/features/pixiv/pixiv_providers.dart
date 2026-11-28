import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/providers.dart';
import '../../data/models/pixiv_artwork.dart';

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

enum PixivTopic {
  landscape('风景', '風景'),
  animals('动物', '動物'),
  plants('植物', '植物');

  const PixivTopic(this.label, this.query);

  final String label;
  final String query;
}

class PixivSearchState {
  const PixivSearchState({
    this.query = '',
    this.topic,
    this.items = const [],
    this.nextPage,
    this.loading = false,
    this.error,
  });

  final String query;
  final PixivTopic? topic;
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

  Future<void> discover(PixivTopic topic) =>
      _start(PixivSearchState(query: topic.query, topic: topic, nextPage: 1));

  Future<void> submit(String query) =>
      _start(PixivSearchState(query: query, nextPage: 1));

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

  Future<void> _load(PixivSearchState previous, int pageNumber) async {
    final token = CancelToken();
    _active = token;
    state = PixivSearchState(
      query: previous.query,
      topic: previous.topic,
      items: previous.items,
      nextPage: pageNumber,
      loading: true,
    );
    try {
      final page = await ref.read(pixivRepositoryProvider).search(
            previous.query,
            pageNumber,
            cancelToken: token,
          );
      if (token.isCancelled) return;
      final seen = previous.items.map((item) => item.id).toSet();
      state = PixivSearchState(
        query: previous.query,
        topic: previous.topic,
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
        topic: previous.topic,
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
