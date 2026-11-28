import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/models/pixiv_artwork.dart';
import 'pixiv_image.dart';
import 'pixiv_providers.dart';

class PixivReaderPage extends ConsumerWidget {
  const PixivReaderPage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pixivArtworkProvider(id);
    final artwork = ref.watch(provider);
    return AppGlassPage(
      appBar: AppGlassAppBar(
        leading: AppIconButton(
          tooltip: '返回',
          glassTransparent: true,
          icon: const SvgIcon(AppIcons.back, size: 20),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/pixiv');
            }
          },
        ),
        title: Text(
          artwork.valueOrNull?.title ?? 'Pixiv',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        top: false,
        child: artwork.when(
          data: (work) => _ArtworkImages(artwork: work),
          loading: () => const Center(
            child: AppProgressIndicator.circular(
              size: 24,
              semanticsLabel: '正在加载作品',
            ),
          ),
          error: (error, _) {
            final failure =
                error is PixivFailure ? error : PixivFailure.invalidResponse;
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(failure.message, textAlign: TextAlign.center),
                    if (failure != PixivFailure.unsupported &&
                        failure != PixivFailure.unavailable)
                      AppButton.text(
                        onPressed: () => ref.invalidate(provider),
                        child: const Text('重试'),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ArtworkImages extends StatelessWidget {
  const _ArtworkImages({required this.artwork});

  final PixivArtwork artwork;

  @override
  Widget build(BuildContext context) {
    final text = artwork.pages.length > 1
        ? '${artwork.author} · ${artwork.pages.length} 页'
        : artwork.author;
    return ColoredBox(
      color: AppColors.readerBg,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pixels = (constraints.maxWidth *
                      MediaQuery.devicePixelRatioOf(context))
                  .ceil();
              return ListView.builder(
                key: const ValueKey('pixiv-reader-images'),
                itemCount: artwork.pages.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Text(
                        text,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.readerInk,
                        ),
                      ),
                    );
                  }
                  final page = artwork.pages[index - 1];
                  return AspectRatio(
                    aspectRatio: page.width / page.height,
                    child: PixivImage(
                      uri: page.image,
                      fit: BoxFit.contain,
                      semanticLabel: '第 $index 页',
                      cacheWidth: math.min(page.width, math.max(1, pixels)),
                      color: AppColors.readerInk,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
