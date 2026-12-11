import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/data/local/pixiv_image_cache.dart';

void main() {
  test('图片在内存和磁盘复用，磁盘到达字节上限会淘汰旧图', () async {
    final directory = await Directory.systemTemp.createTemp('pixiv-cache-test');
    addTearDown(() => directory.delete(recursive: true));
    PixivImageCache cache() => PixivImageCache(
          directory: () async => directory,
          memoryLimit: 3,
          diskLimit: 5,
        );
    final first = Uri.https('i.pximg.net', '/a.jpg');
    final second = Uri.https('i.pximg.net', '/b.jpg');
    final session = cache();
    var requests = 0;
    Future<Uint8List> download() async {
      requests++;
      return Uint8List.fromList([1, 2, 3]);
    }

    expect(await session.load(first, download), [1, 2, 3]);
    expect(await session.load(first, download), [1, 2, 3]);
    await session.pendingWrites;
    expect(await cache().load(first, download), [1, 2, 3]);
    expect(requests, 1);
    await session.load(second, download);
    await session.pendingWrites;
    expect(await directory.list().length, 1);
    expect(requests, 2);
  });

  test('清空时仍在下载的图片不会写回缓存', () async {
    final root = await Directory.systemTemp.createTemp('pixiv-clear-test');
    addTearDown(() => root.delete(recursive: true));
    final directory = Directory('${root.path}${Platform.pathSeparator}images');
    final cache = PixivImageCache(directory: () async => directory);
    final uri = Uri.https('i.pximg.net', '/a.jpg');
    final pending = Completer<Uint8List>();
    final started = Completer<void>();
    final result = cache.load(uri, () {
      started.complete();
      return pending.future;
    });
    await started.future;
    await cache.clear();
    pending.complete(Uint8List.fromList([1]));
    expect(await result, [1]);
    expect(await directory.exists(), isFalse);
    expect(await cache.load(uri, () async => Uint8List.fromList([2])), [2]);
    await cache.pendingWrites;
  });
}
