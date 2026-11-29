import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/models/pixiv_artwork.dart';
import '../album/widgets/chapter_tile.dart';
import 'pixiv_image.dart';
import 'pixiv_page.dart';
import 'pixiv_providers.dart';
import 'pixiv_reader_page.dart';
import 'pixiv_save.dart';

class PixivDetailPage extends ConsumerWidget {
  const PixivDetailPage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pixivArtworkProvider(id);
    return ref.watch(provider).when(
          data: (artwork) => _ArtworkContent(id: id, artwork: artwork),
          loading: () => AppGlassPage(
            appBar: AppGlassAppBar(
              leading: _backButton(context),
              title: _IdBadge(id),
            ),
            body: const Center(
              child: AppProgressIndicator.circular(
                size: 24,
                semanticsLabel: '正在加载作品',
              ),
            ),
          ),
          error: (error, _) {
            final failure =
                error is PixivFailure ? error : PixivFailure.invalidResponse;
            return AppGlassPage(
              appBar: AppGlassAppBar(
                leading: _backButton(context),
                title: _IdBadge(id),
              ),
              body: Center(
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
              ),
            );
          },
        );
  }

  static Widget _backButton(BuildContext context) => AppIconButton(
        tooltip: '返回',
        glassTransparent: true,
        icon: const SvgIcon(AppIcons.back, size: 20),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go('/pixiv'),
      );
}

class _ArtworkContent extends ConsumerStatefulWidget {
  const _ArtworkContent({required this.id, required this.artwork});

  final String id;
  final PixivArtwork artwork;

  @override
  ConsumerState<_ArtworkContent> createState() => _ArtworkContentState();
}

class _ArtworkContentState extends ConsumerState<_ArtworkContent> {
  bool _saving = false;

  void _read([int page = 1]) => unawaited(
        context.push<void>(PixivReaderPage.location(widget.id, page: page)),
      );

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await savePixivOriginal(
        context,
        ref,
        widget.id,
        page: widget.artwork.pages.first,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _explore(String query, {String? authorId}) {
    context.go(PixivPage.searchLocation(query, authorId: authorId));
  }

  @override
  Widget build(BuildContext context) {
    final artwork = widget.artwork;
    final scheme = Theme.of(context).colorScheme;
    final cover = artwork.pages.first;
    return AppGlassPage(
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: AppButton(
                onPressed: _read,
                cornerRadius: AppColors.radiusPill,
                leadingIcon: const SvgIcon(AppIcons.bookOpen, size: 18),
                child: const Text('开始阅读'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: AppButton.secondary(
                onPressed: _saving ? null : _save,
                cornerRadius: AppColors.radiusPill,
                child: Text(_saving ? '正在保存' : '保存原图'),
              ),
            ),
          ],
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight:
                MediaQuery.textScalerOf(context).scale(260).clamp(260, 360),
            titleSpacing: 4,
            title: _IdBadge(widget.id),
            leading: PixivDetailPage._backButton(context),
            backgroundColor: context.isLiquidGlass ? Colors.transparent : null,
            surfaceTintColor: Colors.transparent,
            flexibleSpace: Stack(
              fit: StackFit.expand,
              children: [
                FlexibleSpaceBar(
                  background: _CoverHeader(
                    cover: cover.thumbnail ?? cover.image,
                    artwork: artwork,
                    onAuthor: artwork.authorId == null
                        ? null
                        : () => _explore(
                              artwork.author,
                              authorId: artwork.authorId,
                            ),
                  ),
                ),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _CollapsedChrome(),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (artwork.tags.isNotEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final tag in artwork.tags)
                          AppChip(
                            kind: AppChipKind.action,
                            cornerRadius: AppColors.radiusPill,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            label: Text(
                              tag,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption,
                            ),
                            semanticLabel: '搜索标签 $tag',
                            onTap: () => _explore(tag),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  StatRow(
                    items: [
                      (label: '页数', value: '${artwork.pages.length}'),
                      if (artwork.bookmarks case final count?)
                        (label: '收藏', value: '$count'),
                      if (artwork.views case final count?)
                        (label: '浏览', value: '$count'),
                    ],
                  ),
                  if (artwork.pages.length > 1) ...[
                    const SizedBox(height: 18),
                    Text(
                      '页面预览',
                      style: AppTypography.sectionTitle
                          .copyWith(color: scheme.onSurface),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (artwork.pages.length > 1)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: artwork.pages.length,
                itemBuilder: (context, index) {
                  final page = artwork.pages[index];
                  final radius = BorderRadius.circular(AppColors.radiusCard);
                  return Material(
                    color: scheme.surfaceContainer,
                    borderRadius: radius,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _read(index + 1),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PixivImage(
                            uri: page.thumbnail ?? page.image,
                            fit: BoxFit.cover,
                          ),
                          PositionedDirectional(
                            end: 6,
                            bottom: 6,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius:
                                    BorderRadius.circular(AppColors.radiusPill),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                child: Text(
                                  '第 ${index + 1} 页',
                                  style: AppTypography.caption
                                      .copyWith(color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _IdBadge extends StatelessWidget {
  const _IdBadge(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          'Pixiv#$id',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.caption.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _CollapsedChrome extends StatelessWidget {
  const _CollapsedChrome();

  @override
  Widget build(BuildContext context) {
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final height = settings?.minExtent ?? kToolbarHeight;
    final opacity = ((height + 48 - (settings?.currentExtent ?? height)) / 48)
        .clamp(0.0, 1.0);
    if (opacity == 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: AppGlassChrome(
          metalColor: Theme.of(context).colorScheme.surface,
          child: SizedBox(height: height),
        ),
      ),
    );
  }
}

class _CoverHeader extends StatelessWidget {
  const _CoverHeader({
    required this.cover,
    required this.artwork,
    this.onAuthor,
  });

  final Uri cover;
  final PixivArtwork artwork;
  final VoidCallback? onAuthor;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: PixivImage(
            uri: cover,
            fit: BoxFit.cover,
            cacheWidth: 160,
            showStatus: false,
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0xEE000000)],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 96,
                  height: 128,
                  child: PixivImage(
                    uri: cover,
                    fit: BoxFit.cover,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      artwork.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    _AuthorLine(name: artwork.author, onTap: onAuthor),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthorLine extends StatelessWidget {
  const _AuthorLine({required this.name, this.onTap});

  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      '作者：$name',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.caption.copyWith(color: Colors.white70),
    );
    if (onTap == null) return label;
    return InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const SizedBox(width: 4),
          const SvgIcon(AppIcons.forward, size: 12, color: Colors.white70),
        ],
      ),
    );
  }
}
