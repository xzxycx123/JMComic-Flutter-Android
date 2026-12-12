import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import 'pixiv_image.dart';
import 'pixiv_input.dart';
import 'pixiv_providers.dart';
import 'pixiv_rating_badge.dart';
import 'pixiv_save.dart';

class PixivPage extends ConsumerStatefulWidget {
  const PixivPage({super.key, this.query, this.authorId});

  final String? query;
  final String? authorId;

  static String searchLocation(String query, {String? authorId}) => Uri(
        path: '/pixiv/search',
        queryParameters: {'q': query, if (authorId != null) 'author': authorId},
      ).toString();

  @override
  ConsumerState<PixivPage> createState() => _PixivPageState();
}

class _PixivPageState extends ConsumerState<PixivPage> {
  static const _inputHint = '请输入有效的 Pixiv 作品链接或 ID';

  late final _input = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  final _results = ScrollController();
  bool _invalidInput = false;
  PixivRankPeriod _period = PixivRankPeriod.daily;
  PixivArtworkType _type = PixivArtworkType.all;
  PixivContentLevel? _rating;
  List<String> _popularTags = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.query != null) {
        _applyLinkedQuery();
      } else {
        _loadRank(_period);
      }
    });
  }

  @override
  void didUpdateWidget(covariant PixivPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.query, oldWidget.authorId) !=
        (widget.query, widget.authorId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.query != null) _applyLinkedQuery();
      });
    }
  }

  void _applyLinkedQuery() {
    final query = widget.query!;
    final controller = ref.read(pixivSearchProvider.notifier);
    _input.text = query;
    if (_results.hasClients) _results.jumpTo(0);
    if (widget.authorId case final id?) {
      unawaited(controller.author(query, id));
    } else {
      unawaited(controller.submit(query, rating: _rating));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _results.dispose();
    super.dispose();
  }

  void _openArtwork(String id) {
    _focus.unfocus();
    unawaited(context.push<void>('/pixiv/artwork/$id'));
  }

  void _discover(PixivRankPeriod period) {
    _period = period;
    _focus.unfocus();
    _input.clear();
    if (_invalidInput) setState(() => _invalidInput = false);
    if (_results.hasClients) _results.jumpTo(0);
    _loadRank(period);
  }

  Iterable<PixivRankPeriod> _shortcuts(PixivContentLevel level) sync* {
    if (level == PixivContentLevel.allAges) return;
    yield PixivRankPeriod.daily;
    yield PixivRankPeriod.dailyR18;
    if (level == PixivContentLevel.r18g) yield PixivRankPeriod.weeklyR18g;
  }

  void _loadRank(PixivRankPeriod period) {
    final level = ref.read(settingsProvider).pixivContent;
    unawaited(
      ref.read(pixivSearchProvider.notifier).discover(
            period,
            usePreview: TickerMode.of(context) &&
                (period == PixivRankPeriod.daily ||
                    _shortcuts(level).contains(period) ||
                    period == PixivRankPeriod.weeklyR18),
          ),
    );
  }

  void _submit(String text) {
    final input = resolvePixivInput(text);
    if (input.kind == PixivInputKind.empty) return;
    final invalid = input.kind == PixivInputKind.invalid;
    if (_invalidInput != invalid) setState(() => _invalidInput = invalid);
    if (invalid) return;
    if (input.kind == PixivInputKind.artwork) {
      _openArtwork(input.value);
      return;
    }
    _searchFor(input.value);
  }

  void _searchFor(String text) => _openSearch(text);

  void _searchAuthor(String name, String id) => _openSearch(name, authorId: id);

  void _backToDiscovery() =>
      context.canPop() ? context.pop() : context.go('/pixiv');

  void _openSearch(String text, {String? authorId}) {
    _focus.unfocus();
    if (widget.query == null) {
      _input.clear();
      if (_invalidInput) setState(() => _invalidInput = false);
      unawaited(
        context.push<void>(PixivPage.searchLocation(text, authorId: authorId)),
      );
      return;
    }

    if (widget.query == text && widget.authorId == authorId) {
      _applyLinkedQuery();
    } else {
      context.replace(PixivPage.searchLocation(text, authorId: authorId));
    }
  }

  bool _showPeriods = false;

  Widget _rankPicker(BuildContext context, PixivRankPeriod period) =>
      AppButton.text(
        key: const ValueKey('rankPicker'),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        onPressed: () => setState(() => _showPeriods = !_showPeriods),
        child: _RankLabel(period.label),
      );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pixivSearchProvider);
    final level = ref.watch(settingsProvider.select((s) => s.pixivContent));
    if (widget.query == null) {
      // Keep the home warm-up alive across navigation and search overlays.
      ref.watch(pixivRankPreviewProvider(PixivRankPeriod.daily));
    }
    if (widget.query == null && TickerMode.of(context)) {
      final current = state.period ?? _period;
      for (final rank in [
        ..._shortcuts(level),
        if (current.rating == PixivContentLevel.r18 &&
            current.availableFor(level))
          PixivRankPeriod.weeklyR18,
      ]) {
        ref.watch(pixivFirstRankProvider(rank).future);
        if (rank != current &&
            !state.loading &&
            state.items.isNotEmpty &&
            rank.rating != PixivContentLevel.allAges) {
          ref.watch(pixivRankPreviewProvider(rank));
        }
      }
    }
    final source = level == PixivContentLevel.allAges
        ? ref.watch(settingsProvider.select((s) => s.pixivApiSource))
        : PixivApiSource.pictures;
    ref.listen(pixivSearchProvider, (_, next) {
      if (next.period == null || next.items.isEmpty || next.loading) return;
      final counts = <String, int>{};
      for (final item in next.items) {
        for (final tag in item.tags.toSet().where((tag) => tag.isNotEmpty)) {
          counts.update(tag, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      final sorted = counts.keys.toList()
        ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
      _popularTags = sorted.take(12).toList();
    });
    ref.listen(
        settingsProvider.select(
          (s) => (s.pixivApiSource, s.pixivMetadataBase, s.pixivContent),
        ), (previous, next) {
      if (previous?.$3 != next.$3) {
        _popularTags = const [];
        _rating = null;
        ref.invalidate(pixivSearchProvider);
      }
      final current = ref.read(pixivSearchProvider);
      if (widget.query == null) {
        final period = current.period ?? _period;
        _discover(
          period.availableFor(next.$3) ? period : PixivRankPeriod.daily,
        );
      } else {
        _applyLinkedQuery();
      }
    });
    final scheme = Theme.of(context).colorScheme;
    final inputError = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _inputHint,
          style: AppTypography.caption.copyWith(color: scheme.error),
        ),
      ),
    );
    final content = SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const SvgIllustration(
                          AppIcons.pixiv,
                          width: 26,
                          height: 26,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Pixiv',
                          style: AppTypography.wordmark.copyWith(
                            color: widget.query == null ? scheme.primary : null,
                          ),
                        ),
                        const Spacer(),
                        AppIconButton(
                          icon: const SvgIcon(AppIcons.settings, size: 18),
                          tooltip: 'Pixiv 线路：${source.label}',
                          color: widget.query == null ? scheme.primary : null,
                          glassTransparent: true,
                          onPressed: () => context.push('/mine/settings/pixiv'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFieldTapRegion(
                      child: Row(
                        children: [
                          Expanded(
                            child: AppSearchBar(
                              controller: _input,
                              focusNode: _focus,
                              decoration: const InputDecoration(
                                hintText: '关键词、作品链接或 ID',
                              ),
                              textInputAction: TextInputAction.search,
                              onSubmitted: _submit,
                              onTapOutside: (_) => _focus.unfocus(),
                              onChanged: (_) {
                                if (_invalidInput) {
                                  setState(() => _invalidInput = false);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppIconButton(
                            icon: const SvgIcon(AppIcons.search, size: 20),
                            tooltip: '搜索或打开作品',
                            color: widget.query == null ? scheme.primary : null,
                            glassTransparent: true,
                            onPressed: () => _submit(_input.text),
                          ),
                        ],
                      ),
                    ),
                    if (context.isLiquidGlass)
                      GlassMaterialize(
                        visible: _invalidInput,
                        maintainState: false,
                        child: inputError,
                      )
                    else if (_invalidInput)
                      inputError,
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => _buildResults(
                    context,
                    state,
                    constraints.maxWidth,
                    level,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return AppGlassPage(
      showBackground: widget.query != null,
      body: widget.query != null && !context.isLiquidGlass
          ? Stack(
              fit: StackFit.expand,
              children: [content, AppBackEdge(onBack: _backToDiscovery)],
            )
          : content,
    );
  }

  Widget _buildResults(
    BuildContext context,
    PixivSearchState state,
    double width,
    PixivContentLevel level,
  ) {
    const gutter = 16.0;
    const spacing = 12.0;
    const coverRatio = 4 / 3;
    final coverHeight = (width - 2 * gutter - spacing) / 2 / coverRatio;
    final text = MediaQuery.textScalerOf(context);
    final textHeight = text.scale(13) * 1.32 + text.scale(12) * 1.4 + 22;
    final scheme = Theme.of(context).colorScheme;
    final period = widget.query == null ? state.period ?? _period : null;
    final showTags = period != null &&
        (_popularTags.isNotEmpty || level != PixivContentLevel.allAges);
    final showRatings = period == null && level != PixivContentLevel.allAges;
    final items = state.items
        .where(
          (item) =>
              (_type == PixivArtworkType.all || item.type == _type) &&
              (!showRatings || _rating == null || item.rating == _rating),
        )
        .toList();
    final featured = period != null && items.length > 4
        ? items.take(4).toList()
        : const <PixivSearchHit>[];
    final grid =
        featured.isEmpty ? items : items.skip(featured.length).toList();
    Widget card(PixivSearchHit item) => _ResultTile(
          key: ValueKey(item.id),
          item: item,
          coverRatio: coverRatio,
          onTap: () => _openArtwork(item.id),
          onAuthor: item.authorId == null
              ? null
              : () => _searchAuthor(item.author, item.authorId!),
          onTag: item.tags.isEmpty ? null : () => _searchFor(item.tags.first),
          onSave: () => savePixivOriginal(this.context, ref, item.id),
        );
    final footer = state.error?.message ??
        (items.isEmpty &&
                !state.loading &&
                (state.period != null || state.query.isNotEmpty)
            ? '暂无符合条件的作品'
            : null);
    return CustomScrollView(
      controller: _results,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding:
                EdgeInsets.fromLTRB(gutter, 2, gutter, period == null ? 6 : 12),
            child: period == null
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Text('搜索结果', style: AppTypography.sectionTitle),
                      ),
                      AppButton.text(
                        height: 30,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        onPressed: _backToDiscovery,
                        child: const Text('返回发现', style: AppTypography.caption),
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Text('发现', style: AppTypography.sectionTitle),
                      ),
                      _rankPicker(context, period),
                    ],
                  ),
          ),
        ),
        if (period != null)
          SliverToBoxAdapter(
            child: InlineOptions(
              expanded: _showPeriods,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final option in PixivRankPeriod.values
                        .where((p) => p.availableFor(level)))
                      ChoiceChip(
                        key: ValueKey(option),
                        label: Text(option.label, style: AppTypography.caption),
                        selected: option == period,
                        onSelected: (_) {
                          setState(() => _showPeriods = false);
                          if (option != period) _discover(option);
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (showRatings)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(gutter, 2, gutter, 10),
              child: Row(
                children: [
                  for (final rating in [
                    null,
                    ...PixivContentLevel.values.take(level.index + 1),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: AppChip(
                        key: ValueKey<PixivContentLevel?>(rating),
                        kind: AppChipKind.choice,
                        label: Text(
                          rating?.label ?? '全部分级',
                          style: AppTypography.caption,
                        ),
                        selected: _rating == rating,
                        cornerRadius: AppColors.radiusPill,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        onTap: () {
                          if (_rating == rating) return;
                          setState(() => _rating = rating);
                          if (widget.authorId == null) {
                            unawaited(
                              ref
                                  .read(pixivSearchProvider.notifier)
                                  .submit(widget.query!, rating: rating),
                            );
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (showTags)
          SliverToBoxAdapter(
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(36),
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: gutter),
                scrollDirection: Axis.horizontal,
                clipBehavior: context.isLiquidGlass ? Clip.none : Clip.hardEdge,
                children: [
                  for (final rank in _shortcuts(level))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Center(
                        child: AppChip(
                          kind: AppChipKind.choice,
                          label: Text(
                            rank.rating.label,
                            style: AppTypography.caption,
                          ),
                          selected: period.rating == rank.rating,
                          cornerRadius: AppColors.radiusPill,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          onTap: () => _discover(rank),
                        ),
                      ),
                    ),
                  for (final tag in _popularTags)
                    if (!RegExp(r'^R-?18G?$', caseSensitive: false)
                        .hasMatch(tag))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Center(
                          child: AppChip(
                            kind: AppChipKind.choice,
                            label: Text(tag, style: AppTypography.caption),
                            cornerRadius: AppColors.radiusPill,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            onTap: () => _searchFor(tag),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              showTags ? 12 : 2,
              gutter,
              14,
            ),
            child: context.isLiquidGlass
                ? GlassSegmentedControl(
                    segments: [
                      for (final type in PixivArtworkType.values)
                        GlassSegment(label: type.label),
                    ],
                    selectedIndex: _type.index,
                    onSegmentSelected: (index) {
                      final type = PixivArtworkType.values[index];
                      if (_type != type) setState(() => _type = type);
                    },
                    quality: GlassQuality.premium,
                  )
                : AppSegmentedControl<PixivArtworkType>(
                    segments: [
                      for (final type in PixivArtworkType.values)
                        AppSegment(value: type, label: Text(type.label)),
                    ],
                    selected: _type,
                    onChanged: (type) => setState(() => _type = type),
                  ),
          ),
        ),
        if (featured.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SizedBox(
              height: 126 / coverRatio + textHeight,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: gutter),
                scrollDirection: Axis.horizontal,
                itemCount: featured.length,
                separatorBuilder: (_, __) => const SizedBox(width: spacing),
                itemBuilder: (_, index) => SizedBox(
                  width: 126,
                  child: card(featured[index]),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 10),
              child: Text('更多榜单作品', style: AppTypography.sectionTitle),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: gutter),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              mainAxisExtent: coverHeight + textHeight,
            ),
            itemCount: grid.length,
            itemBuilder: (_, index) => card(grid[index]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(gutter, 16, gutter, 108),
            child: Column(
              children: [
                if (footer != null)
                  Text(
                    footer,
                    textAlign: TextAlign.center,
                    style: AppTypography.body.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (state.loading)
                  AppProgressIndicator.circular(
                    size: 22,
                    semanticsLabel: period == null ? '正在搜索' : '正在加载作品',
                  ),
                if (!state.loading && state.nextPage != null)
                  AppButton.text(
                    onPressed: () => unawaited(
                      ref.read(pixivSearchProvider.notifier).loadMore(),
                    ),
                    child: Text(state.error == null ? '加载更多' : '重试'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RankLabel extends StatelessWidget {
  const _RankLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: AppTypography.caption),
          const SizedBox(width: 4),
          const SvgIcon(AppIcons.chevronDown, size: 14),
        ],
      );
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    super.key,
    required this.item,
    required this.coverRatio,
    required this.onTap,
    required this.onSave,
    this.onAuthor,
    this.onTag,
  });

  final PixivSearchHit item;
  final double coverRatio;
  final VoidCallback onTap;
  final VoidCallback onSave;
  final VoidCallback? onAuthor;
  final VoidCallback? onTag;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(
      ClipboardData(text: 'https://www.pixiv.net/artworks/${item.id}'),
    );
    if (context.mounted) {
      AppToast.show(
        context,
        '已复制作品链接',
        icon: AppIcons.check,
        useGlassToast: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppColors.radiusCard);
    final actions = [
      ('查看详情', AppIcons.bookOpen, onTap),
      if (onAuthor != null) ('查看画师作品', AppIcons.user, onAuthor!),
      if (onTag != null) ('搜索主标签', AppIcons.search, onTag!),
      ('复制作品链接', AppIcons.share, () => unawaited(_copy(context))),
      ('保存首图', AppIcons.download, onSave),
    ];
    Widget preview() => PixivImage(
          uri: item.thumbnail,
          fit: BoxFit.cover,
          cacheWidth: 480,
        );
    final card = AppSurface(
      borderRadius: radius,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: coverRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: scheme.surfaceContainerHigh,
                    child: preview(),
                  ),
                  if (item.rating != PixivContentLevel.allAges)
                    PositionedDirectional(
                      start: 6,
                      bottom: 6,
                      child: PixivRatingBadge(item.rating),
                    ),
                  if (item.pageCount > 1 || item.bookmarks != null)
                    PositionedDirectional(
                      end: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.surface.withValues(alpha: .9),
                          borderRadius:
                              BorderRadius.circular(AppColors.radiusPill),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: Row(
                            children: [
                              if (item.pageCount > 1) ...[
                                const SvgIcon(AppIcons.photo, size: 12),
                                Text(
                                  ' ${item.pageCount}',
                                  style: AppTypography.micro,
                                ),
                              ],
                              if (item.bookmarks case final count?) ...[
                                if (item.pageCount > 1)
                                  const SizedBox(width: 6),
                                const SvgIcon(AppIcons.bookmark, size: 12),
                                Text(' $count', style: AppTypography.micro),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.title,
                      style: AppTypography.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      item.author,
                      style: AppTypography.caption
                          .copyWith(color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (context.isLiquidGlass) {
      final theme = AppGlassTheme.of(context);
      return GlassContextMenu(
        quality: AppGlassTheme.overlayQuality,
        settings: theme.overlay,
        rowBorderRadius: AppColors.radiusCard,
        previewBuilder: (_) => preview(),
        actions: [
          for (final (label, icon, run) in actions)
            GlassContextMenuAction(
              icon: SvgIcon(icon, size: 18),
              onPressed: run,
              child: Text(label),
            ),
        ],
        child: card,
      );
    }
    return GestureDetector(
      onLongPress: () async {
        final action = await AppSheet.show<VoidCallback>(
          context: context,
          useRootNavigator: true,
          builder: (sheet) => ListView(
            primary: false,
            shrinkWrap: true,
            children: [
              for (final (label, icon, run) in actions)
                AppListTile(
                  title: Text(label),
                  leading: SvgIcon(icon, size: 18),
                  onTap: () => Navigator.of(sheet).pop(run),
                ),
            ],
          ),
        );
        if (context.mounted) action?.call();
      },
      child: card,
    );
  }
}
