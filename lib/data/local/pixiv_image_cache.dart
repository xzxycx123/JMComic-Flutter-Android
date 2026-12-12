import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class PixivImageCache {
  PixivImageCache({
    Future<Directory> Function()? directory,
    this.memoryLimit = 24 * 1024 * 1024,
    this.diskLimit = 128 * 1024 * 1024,
  }) : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;
  final int memoryLimit;
  final int diskLimit;
  final _memory = <Uri, Uint8List>{};
  int _memoryBytes = 0;
  int _generation = 0;
  int _writeSequence = 0;
  Future<void> _diskTail = Future<void>.value();

  Future<void> get pendingWrites => _diskTail;

  static Future<Directory> _defaultDirectory() async {
    final cache = await getApplicationCacheDirectory();
    return Directory('${cache.path}${Platform.pathSeparator}pixiv-images-v1');
  }

  Future<Uint8List> load(Uri uri, Future<Uint8List> Function() download) async {
    final generation = _generation;
    final cached = _memory.remove(uri);
    if (cached != null) {
      _memory[uri] = cached;
      return cached;
    }
    final name = sha256.convert(uri.toString().codeUnits).toString();
    final onDisk = await _disk<Uint8List>((dir) async {
      if (generation != _generation) return null;
      final file = _file(dir, name);
      if (!await file.exists()) return null;
      final length = await file.length();
      if (length == 0 || length > diskLimit) return null;
      final bytes = await file.readAsBytes();
      await file.setLastModified(DateTime.now());
      return bytes;
    });
    final bytes = onDisk ?? await download();
    if (generation != _generation || bytes.isEmpty) return bytes;

    if (bytes.length <= memoryLimit) {
      _memoryBytes -= _memory.remove(uri)?.length ?? 0;
      _memory[uri] = bytes;
      _memoryBytes += bytes.length;
      while (_memoryBytes > memoryLimit) {
        _memoryBytes -= _memory.remove(_memory.keys.first)!.length;
      }
    }
    if (onDisk == null && bytes.length <= diskLimit) {
      // A decoded frame need not wait for fsync and a directory-wide LRU scan.
      // Writes, evictions and clear() are still ordered on the same queue.
      final sequence = ++_writeSequence;
      unawaited(_disk<void>((dir) async {
        if (generation != _generation) return;
        await dir.create(recursive: true);
        final file = _file(dir, name);
        final pending = _file(dir, '$name.tmp');
        try {
          await pending.writeAsBytes(bytes, flush: true);
          await pending.rename(file.path);
        } finally {
          if (await pending.exists()) await pending.delete();
        }
        // A burst of thumbnails needs just one directory scan.
        if (sequence == _writeSequence) await _prune(dir);
      }));
    }
    return bytes;
  }

  Future<void> clear() async {
    _generation++;
    _memory.clear();
    _memoryBytes = 0;
    await _disk<void>(
      (dir) async {
        if (await dir.exists()) await dir.delete(recursive: true);
      },
      reportErrors: true,
    );
  }

  File _file(Directory dir, String name) =>
      File('${dir.path}${Platform.pathSeparator}$name');

  Future<void> _prune(Directory dir) async {
    final entries = <(File, FileStat)>[];
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final stat = await entity.stat();
      entries.add((entity, stat));
      total += stat.size;
    }
    if (total <= diskLimit) return;
    entries.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (file, stat) in entries) {
      await file.delete();
      total -= stat.size;
      if (total <= diskLimit) break;
    }
  }

  Future<T?> _disk<T>(
    Future<T?> Function(Directory) operation, {
    bool reportErrors = false,
  }) {
    final result = _diskTail.then((_) async {
      try {
        return await operation(await _directory());
      } on FileSystemException {
        if (reportErrors) rethrow;
        return null;
      } on MissingPluginException {
        if (reportErrors) rethrow;
        return null;
      }
    });
    _diskTail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
}
