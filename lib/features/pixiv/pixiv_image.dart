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
  });

  final Uri uri;
  final BoxFit fit;
  final String? semanticLabel;
  final int? cacheWidth;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pixivImageProvider(uri);
    Widget retry() => Center(
          child: AppIconButton(
            icon: const SvgIcon(AppIcons.refresh, size: 19),
            tooltip: '重新加载图片',
            glassTransparent: true,
            color: color,
            onPressed: () => ref.invalidate(provider),
          ),
        );

    return ref.watch(provider).when(
          skipLoadingOnRefresh: false,
          data: (bytes) => Image.memory(
            bytes,
            cacheWidth: cacheWidth,
            fit: fit,
            semanticLabel: semanticLabel,
            excludeFromSemantics: semanticLabel == null,
            errorBuilder: (_, __, ___) => retry(),
          ),
          loading: () => Center(
            child: AppProgressIndicator.circular(
              size: 18,
              color: color,
              semanticsLabel: '正在加载图片',
            ),
          ),
          error: (_, __) => retry(),
        );
  }
}
