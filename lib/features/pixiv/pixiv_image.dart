import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/app_icons.dart';
import '../../core/ui/glass/app_glass.dart';
import 'pixiv_providers.dart';

class PixivImage extends ConsumerWidget {
  const PixivImage({
    super.key,
    required this.uri,
    required this.fit,
    this.semanticLabel,
    this.cacheWidth,
    this.color,
    this.thumbnail,
    this.showStatus = true,
  });

  final Uri uri;
  final BoxFit fit;
  final String? semanticLabel;
  final int? cacheWidth;
  final Color? color;
  final Uri? thumbnail;
  final bool showStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pixivImageProvider(uri);
    final preview = thumbnail;
    final thumbnailBytes = preview != null && preview != uri
        ? ref.watch(pixivImageProvider(preview)).valueOrNull
        : null;
    final reduceMotion = AppGlassTheme.of(context).reduceMotion;
    Widget retry() => !showStatus
        ? const SizedBox.expand()
        : Center(
            child: AppIconButton(
              icon: const SvgIcon(AppIcons.refresh, size: 19),
              tooltip: '重新加载图片',
              glassTransparent: true,
              color: color,
              onPressed: () => ref.invalidate(provider),
            ),
          );

    final result = ref.watch(provider);
    final showProgress = showStatus && (thumbnailBytes == null || result.isRefreshing);
    final image = result.when(
      skipLoadingOnRefresh: false,
      data: (bytes) => Image.memory(
        bytes,
        cacheWidth: cacheWidth,
        fit: fit,
        semanticLabel: semanticLabel,
        excludeFromSemantics: semanticLabel == null,
        frameBuilder: (context, child, frame, synchronous) {
          if (synchronous) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: child,
          );
        },
        errorBuilder: (_, __, ___) => retry(),
      ),
      loading: () => !showProgress
          ? const SizedBox.expand()
          : Center(
              child: AppProgressIndicator.circular(
                size: 18,
                color: color,
                semanticsLabel: '正在加载图片',
              ),
            ),
      error: (_, __) => retry(),
    );
    if (thumbnailBytes == null) return image;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          thumbnailBytes,
          fit: fit,
          cacheWidth: 480,
          excludeFromSemantics: true,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
        image,
      ],
    );
  }
}
