class PixivSearchHit {
  const PixivSearchHit({
    required this.id,
    required this.title,
    required this.author,
    required this.thumbnail,
  });

  final String id;
  final String title;
  final String author;
  final Uri thumbnail;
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
  });

  final String title;
  final String author;
  final List<PixivArtworkPage> pages;
}

class PixivArtworkPage {
  const PixivArtworkPage({
    required this.image,
    required this.width,
    required this.height,
  });

  final Uri image;
  final int width;
  final int height;
}

enum PixivFailure implements Exception {
  unavailable('此作品无法在 Pixiv 阅读器中显示'),
  unsupported('此作品类型暂不支持'),
  invalidResponse('Pixiv 返回的数据无法读取'),
  rateLimited('请求过于频繁，请稍后重试'),
  network('无法连接 Pixiv，请检查网络后重试'),
  image('图片加载失败');

  const PixivFailure(this.message);

  final String message;
}
