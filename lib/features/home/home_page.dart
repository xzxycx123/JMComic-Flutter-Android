import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/jm_constants.dart';
import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/icons/app_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/error_log.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/home_feed.dart';
import '../../data/models/jm_category.dart';
import '../../data/models/jm_promote_module.dart';
import 'home_likes.dart';
import 'home_providers.dart';
import 'widgets/album_card.dart';
import 'widgets/category_chips.dart';
import 'widgets/feed_skeleton.dart';
import 'widgets/hero_banner.dart';
import 'widgets/section_header.dart';
import 'widgets/sort_chips.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final ScrollController _controller = ScrollController();
  bool _elevated = false;

  /// 排序条折叠状态：默认展开，收起后仍显示当前排序。
  bool _sortCollapsed = false;

  void _toggleSort() => setState(() => _sortCollapsed = !_sortCollapsed);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    final elevated = _controller.offset > 40;
    if (elevated != _elevated) {
      setState(() => _elevated = elevated);
    }
    if (!_controller.hasClients) return;
    final remaining = _controller.position.maxScrollExtent - _controller.offset;
    if (remaining < AppConfig.loadMoreThreshold) {
      ref.read(homeFeedProvider.notifier).loadMore();
    }
  }

  void _openAlbum(String albumId) => context.push('/album/$albumId');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final feedState = ref.watch(homeFeedProvider);
    final settings = ref.watch(settingsProvider);

    return AppGlassPage(
      showBackground: false,
      backgroundColor: context.isLiquidGlass ? Colors.transparent : null,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          edgeOffset: 56,
          onRefresh: () => ref.read(homeFeedProvider.notifier).refresh(),
          child: CustomScrollView(
            controller: _controller,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverAppBar(
                floating: true,
                pinned: false,
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                backgroundColor: _elevated && !context.isLiquidGlass
                    ? scheme.surface.withValues(alpha: 0.86)
                    : Colors.transparent,
                flexibleSpace: _elevated && context.isLiquidGlass
                    ? const AppGlassChrome(child: SizedBox.expand())
                    : null,
                titleSpacing: 16,
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const BrandMark(size: 26),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppConfig.appName,
                          style: AppTypography.wordmark
                              .copyWith(color: scheme.onSurface),
                        ),
                      ),
                    ),
                  ],
                ),
                actions: <Widget>[
                  _AppBarAction(
                    icon: AppIcons.search,
                    tooltip: '搜索',
                    onTap: () => context.push('/search'),
                  ),
                  _AppBarAction(
                    icon: AppIcons.theme,
                    tooltip: '切换主题',
                    onTap: () {
                      final next = settings.themeMode == AppThemeMode.light
                          ? AppThemeMode.dark
                          : AppThemeMode.light;
                      ref.read(settingsProvider.notifier).setThemeMode(next);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              ...feedState.when(
                skipLoadingOnRefresh: false,
                loading: () => <Widget>[
                  const SliverFillRemaining(
                    hasScrollBody: true,
                    child: FeedSkeleton(),
                  ),
                ],
                error: (error, stackTrace) => <Widget>[
                  SliverFillRemaining(
                    hasScrollBody: true,
                    child: EmptyState(
                      illustration: AppIllustrations.errorNetwork,
                      title: '线路暂时不可用',
                      error: error,
                      actionLabel: '重新加载',
                      onAction: () {
                        retryFailedBootstrap(ref);
                        if (ref.read(homeRepositoryProvider).hasError) {
                          ref.invalidate(homeRepositoryProvider);
                        }
                        ref.invalidate(homeFeedProvider);
                      },
                    ),
                  ),
                ],
                data: (feed) => _buildContent(context, feed),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context, HomeFeed feed) {
    final categories = _categoriesOf(feed);
    final selection = ref.watch(selectedCategoryProvider);
    final selectedCategory = selection.id;
    final activeCategory = _categoryOf(categories, selectedCategory);
    // 选中具体分类时整页切到「筛选结果」：轮播 / 推荐分节是全局内容，留着只会
    // 让人觉得标签没生效，这里直接隐藏，只留分类条 + 排序 + 该分类的瀑布流。
    final filtered = selectedCategory.isNotEmpty && selectedCategory != '0';
    final scheme = Theme.of(context).colorScheme;
    final loadingMore = ref.watch(loadingMoreProvider);
    final loadMoreError = ref.watch(loadMoreErrorProvider);

    return <Widget>[
      if (feed.fromCache && feed.updatedAt != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: <Widget>[
                IconTheme(
                  data: IconThemeData(color: scheme.onSurfaceVariant),
                  child: const SvgIcon(AppIcons.refresh, size: 14),
                ),
                const SizedBox(width: 6),
                Text(
                  '上次内容 · ${_formatClock(feed.updatedAt!)} · 正在更新',
                  style: AppTypography.micro
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      if (!filtered && feed.banners.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: HeroBanner(
              banners: feed.banners,
              onTap: (album) => _openAlbum(album.id),
            ),
          ),
        ),
      SliverPersistentHeader(
        pinned: true,
        delegate: CategoryBarDelegate(
          categories: categories,
          selectedId: selectedCategory,
          background: scheme.surface,
          divider: scheme.outlineVariant,
          onSelected: (id) {
            _controller.jumpTo(0);
            ref.read(homeFeedProvider.notifier).selectCategory(id);
          },
        ),
      ),
      if (filtered && (activeCategory?.subs.isNotEmpty ?? false))
        SliverToBoxAdapter(
          child: SubCategoryChips(
            subs: activeCategory?.subs ?? const <JmSubCategory>[],
            selectedSlug: selection.sub,
            onSelected: (slug) {
              _controller.jumpTo(0);
              ref.read(homeFeedProvider.notifier).selectSub(slug);
            },
          ),
        ),
      if (feed.partialErrors.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              feed.partialErrors.join(' · '),
              style:
                  AppTypography.micro.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      if (!filtered) ..._buildModules(feed.modules),
      SliverToBoxAdapter(
        child: SortChips(
          selected: ref.watch(albumOrderProvider),
          collapsed: _sortCollapsed,
          onToggle: _toggleSort,
          onSelected: (order) {
            _controller.jumpTo(0);
            ref.read(homeFeedProvider.notifier).selectOrder(order);
          },
        ),
      ),
      SliverToBoxAdapter(
        child: SectionHeader(
          title: filtered ? (activeCategory?.name ?? '分类结果') : '最新上架',
          onMore: filtered ? null : () => context.push('/search'),
        ),
      ),
      if (filtered)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              _filterSummary(feed, activeCategory, selection.sub),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  AppTypography.micro.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            // 卡片正文是「2 行标题 + 作者 + 标签行」，字号放大时按比例放宽卡片
            // 高度（scale=1 时仍是 0.52，不影响首屏卡片数量）。
            childAspectRatio: albumGridAspectRatio(context),
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final album = feed.grid[index];
              return LikesAlbumCard(
                album: album,
                onTap: () => _openAlbum(album.id),
              );
            },
            childCount: feed.grid.length,
          ),
        ),
      ),
      if (feed.grid.isEmpty && !loadingMore && loadMoreError == null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 32),
            child: EmptyState(
              illustration: AppIllustrations.emptySearch,
              title: filtered ? '「${activeCategory?.name ?? '该分类'}」暂无内容' : '暂时没有内容',
              description: filtered ? '换个分类或排序再试试' : '下拉刷新试试',
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: _GridFooter(
          loading: loadingMore,
          error: loadMoreError,
          exhausted: feed.grid.isEmpty,
          onRetry: () => ref.read(homeFeedProvider.notifier).retry(),
        ),
      ),
    ];
  }

  /// 筛选态的一行说明：分类 / 二级分类 + 本分类实际总数 + 当前排序。
  ///
  /// 总数用瀑布流响应里的 `total`（有 10000 上限，触顶显示 `10,000+`）：
  /// `/categories.total_albums` 与筛选接口并不一致（韓漫 total=2276 / total_albums=132372）。
  String _filterSummary(
    HomeFeed feed,
    JmCategory? category,
    String subSlug,
  ) {
    final order = ref.watch(albumOrderProvider);
    final parts = <String>[
      '已筛选「${category?.name ?? '该分类'}」',
      if (subSlug.isNotEmpty) _subName(category, subSlug),
    ];
    final total = _gridTotalText(feed);
    if (total.isNotEmpty) {
      parts.add('共 $total 本');
    } else if ((category?.totalAlbums ?? 0) > 0) {
      parts.add('共 ${_groupDigits(category?.totalAlbums ?? 0)} 本');
    }
    parts.add('排序：${order.label}');
    return parts.join(' · ');
  }

  static String _subName(JmCategory? category, String subSlug) {
    for (final sub in category?.subs ?? const <JmSubCategory>[]) {
      if (sub.slug == subSlug) return sub.name;
    }
    return subSlug;
  }

  static String _gridTotalText(HomeFeed feed) {
    if (feed.gridTotal <= 0) return '';
    final text = _groupDigits(feed.gridTotal);
    return feed.gridTotalCapped ? '$text+' : text;
  }

  static String _groupDigits(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
      buffer.write(digits[index]);
    }
    return buffer.toString();
  }

  static JmCategory? _categoryOf(List<JmCategory> categories, String id) {
    for (final category in categories) {
      if (category.id == id) return category;
    }
    for (final item in JmCategoryFallback.items) {
      if (item.id == id) {
        return JmCategory(id: item.id, name: item.name, slug: item.slug);
      }
    }
    return null;
  }

  List<Widget> _buildModules(List<JmPromoteModule> modules) {
    if (modules.isEmpty) return const <Widget>[];
    final result = <Widget>[];
    for (final module in modules) {
      result.add(
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SectionHeader(title: module.title),
              SizedBox(
                height: 248,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: module.items.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final album = module.items[index];
                    return LikesAlbumCard(
                      album: album,
                      layout: AlbumCardLayout.rail,
                      onTap: () => _openAlbum(album.id),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    }
    return result;
  }

  List<JmCategory> _categoriesOf(HomeFeed feed) {
    if (feed.categories.isNotEmpty) return feed.categories;
    return JmCategoryFallback.items
        .map((item) => JmCategory(id: item.id, name: item.name, slug: item.slug))
        .toList(growable: false);
  }

  static String _formatClock(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _AppBarAction extends StatelessWidget {
  const _AppBarAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: context.isLiquidGlass
          ? AppIconButton(
              icon: SvgIcon(icon, size: 20),
              onPressed: onTap,
              tooltip: tooltip,
              color: scheme.onSurface,
            )
          : Tooltip(
              message: tooltip,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppColors.radiusPill),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: SvgIcon(icon, size: 20, color: scheme.onSurface),
                ),
              ),
            ),
    );
  }
}

class _GridFooter extends StatelessWidget {
  const _GridFooter({
    required this.loading,
    required this.error,
    required this.exhausted,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final bool exhausted;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null && !loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(child: LoadMoreError(error: error!, onRetry: onRetry)),
      );
    }
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: AppProgressIndicator.circular(strokeWidth: 2.4),
          ),
        ),
      );
    }
    if (exhausted) return const SizedBox(height: 8);
    return const SizedBox(height: 24);
  }
}
