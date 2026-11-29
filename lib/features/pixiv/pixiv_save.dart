import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as image;

import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/ui/app_toast.dart';
import '../../data/models/pixiv_artwork.dart';
import '../reader/reader_providers.dart';

Future<void> savePixivOriginal(
  BuildContext context,
  WidgetRef ref,
  String id, {
  int index = 0,
  PixivArtworkPage? page,
}) async {
  final repository = ref.read(pixivRepositoryProvider);
  final saver = ref.read(readerImageSaverProvider);
  try {
    final artworkPage = page ?? (await repository.loadArtwork(id)).pages[index];
    final uri = artworkPage.original;
    if (uri == null) {
      if (context.mounted) {
        AppToast.show(context, '该线路未返回原图地址', useGlassToast: true);
      }
      return;
    }
    final bytes = await repository.loadImage(uri);
    final (extension, mimeType) = switch (image.findDecoderForData(bytes)) {
      image.JpegDecoder() => ('jpg', 'image/jpeg'),
      image.PngDecoder() => ('png', 'image/png'),
      image.WebPDecoder() => ('webp', 'image/webp'),
      image.GifDecoder() => ('gif', 'image/gif'),
      _ => throw PixivFailure.image,
    };
    final saved = await saver.saveOriginal(
      'Pixiv_${id}_p$index.$extension',
      bytes,
      mimeType: mimeType,
    );
    if (context.mounted) {
      AppToast.show(
        context,
        '已保存到 ${saved.displayPath}',
        icon: AppIcons.check,
        useGlassToast: true,
      );
    }
  } catch (error) {
    if (context.mounted) {
      AppToast.show(
        context,
        error is PixivFailure ? error.message : '保存原图失败',
        useGlassToast: true,
      );
    }
  }
}
