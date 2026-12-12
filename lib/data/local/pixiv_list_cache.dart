import 'package:hive_ce/hive.dart';

import '../models/pixiv_artwork.dart';

/// One instance per repository. Search terms never go into the feed box.
class PixivListCache {
  PixivListCache(this._box, this._scope);

  final Box<dynamic> _box;
  final String _scope;
  final _seen = <PixivRankPeriod>{};
  final _searches =
      <(String, PixivContentLevel?), (DateTime, PixivSearchPage)>{};

  String _key(PixivRankPeriod period) => 'pixiv.rank.v1.${period.name}';

  // Only restore on first access. Explicit refreshes must hit the network.
  Map? restore(PixivRankPeriod period) {
    if (!_seen.add(period)) return null;
    final record = _box.get(_key(period));
    if (record is! Map || record['scope'] != _scope) return null;
    final time = record['time'];
    if (time is! DateTime ||
        time.isAfter(DateTime.now()) ||
        DateTime.now().difference(time) >= const Duration(minutes: 15)) {
      return null;
    }
    return record;
  }

  Future<void> save(PixivRankPeriod period, List<Map> rows, bool more) async {
    try {
      await _box.put(_key(period), {
        'scope': _scope,
        'time': DateTime.now(),
        'illusts': rows,
        'next_url': more ? 'next' : null,
      });
    } on Exception {
      // A full disk must not prevent displaying a valid response.
    }
  }

  PixivSearchPage? search(String query, PixivContentLevel? rating) {
    final recent = _searches[(query, rating)];
    if (recent == null ||
        DateTime.now().difference(recent.$1) >= const Duration(minutes: 2)) {
      return null;
    }
    return recent.$2;
  }

  void remember(String query, PixivContentLevel? rating, PixivSearchPage page) {
    if (page.items.isEmpty) return;
    _searches.remove((query, rating));
    _searches[(query, rating)] = (DateTime.now(), page);
    if (_searches.length > 12) _searches.remove(_searches.keys.first);
  }

  Future<void> clear() async {
    _searches.clear();
    await _box.deleteAll(PixivRankPeriod.values.map(_key));
  }
}
