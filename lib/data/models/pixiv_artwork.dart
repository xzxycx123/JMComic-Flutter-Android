class PixivSearchHit {
  const PixivSearchHit({
    required this.id,
    required this.title,
    required this.author,
    required this.thumbnail,
    this.tags = const [],
    this.pageCount = 1,
    this.type = PixivArtworkType.illustration,
    this.rating = PixivContentLevel.allAges,
    this.bookmarks,
    this.authorId,
  });

  final String id;
  final String title;
  final String author;
  final Uri thumbnail;
  final List<String> tags;
  final int pageCount;
  final PixivArtworkType type;
  final PixivContentLevel rating;
  final int? bookmarks;
  final String? authorId;
}

class PixivSearchPage {
  const PixivSearchPage({required this.items, required this.nextPage});

  final List<PixivSearchHit> items;
  final int? nextPage;
}

class PixivArtwork {
  const PixivArtwork({
    required this.title,
    required this.author,
    required this.pages,
    this.cover,
    this.tags = const [],
    this.authorId,
    this.bookmarks,
    this.views,
    this.rating = PixivContentLevel.allAges,
  });

  final String title;
  final String author;
  final List<PixivArtworkPage> pages;
  final Uri? cover;
  final List<String> tags;
  final String? authorId;
  final int? bookmarks;
  final int? views;
  final PixivContentLevel rating;
}

class PixivArtworkPage {
  const PixivArtworkPage({
    required this.image,
    required this.width,
    required this.height,
    this.thumbnail,
    this.original,
  });

  final Uri image;
  final int width;
  final int height;
  final Uri? thumbnail;
  final Uri? original;
}

enum PixivArtworkType {
  all('全部'),
  illustration('插画'),
  manga('漫画');

  const PixivArtworkType(this.label);
  final String label;
}

enum PixivRankPeriod {
  daily('今日排行', 'daily', 'day'),
  weekly('本周排行', 'weekly', 'week'),
  monthly('本月排行', 'monthly', 'month'),
  rookie('新人榜', 'rookie', 'week_rookie'),
  original('原创榜', 'original', 'week_original'),
  dailyR18('R18 日榜', '', 'day_r18', PixivContentLevel.r18),
  weeklyR18('R18 周榜', '', 'week_r18', PixivContentLevel.r18),
  weeklyR18g('R18G 周榜', '', 'week_r18g', PixivContentLevel.r18g);

  const PixivRankPeriod(this.label, this.webMode, this.appMode,
      [this.rating = PixivContentLevel.allAges]);
  final String label;
  final String webMode;
  final String appMode;
  final PixivContentLevel rating;

  bool availableFor(PixivContentLevel level) => rating.index <= level.index;
}

enum PixivContentLevel {
  allAges('全年龄'),
  r18('R18'),
  r18g('R18G');

  const PixivContentLevel(this.label);
  final String label;

  String get enabledLabel => this == r18g ? 'R18 / R18G' : label;
}

enum PixivApiSource {
  auto('自动优选'),
  domestic('国内直连镜像'),
  official('国际 - Pixiv 官网'),
  pictures('国际 - pixiv.pictures');

  const PixivApiSource(this.label);
  final String label;
}

class PixivProbeResult {
  const PixivProbeResult(this.label, this.latency, {this.failure, this.host});

  final String label;
  final Duration latency;
  final String? failure;
  final String? host;
}

enum PixivFailure implements Exception {
  unavailable('作品已隐藏、不存在或超出当前分级'),
  accessDenied('当前线路拒绝了详情请求，请重试或检查分级验证状态'),
  unsupported('暂不支持 Pixiv 动图或该作品类型'),
  invalidResponse('Pixiv 返回的数据无法读取'),
  rateLimited('请求过于频繁，请稍后重试'),
  timeout('连接 Pixiv 超时，请稍后重试'),
  network('无法连接 Pixiv，请检查网络后重试'),
  image('图片加载失败');

  const PixivFailure(this.message);

  final String message;
}
