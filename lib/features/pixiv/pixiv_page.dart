import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/models/pixiv_artwork.dart';
import 'pixiv_image.dart';
import 'pixiv_input.dart';
import 'pixiv_providers.dart';

class PixivPage extends ConsumerStatefulWidget {
  const PixivPage({super.key});

  @override
  ConsumerState<PixivPage> createState() => _PixivPageState();
}

class _PixivPageState extends ConsumerState<PixivPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _results = ScrollController();
  bool _invalidInput = false;
  PixivTopic _lastTopic = PixivTopic.landscape;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(pixivSearchProvider).query.isEmpty) {
        unawaited(ref.read(pixivSearchProvider.notifier).discover(_lastTopic));
      }
    });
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

  void _discover(PixivTopic topic) {
    _lastTopic = topic;
    _focus.unfocus();
    _input.clear();
    if (_invalidInput) setState(() => _invalidInput = false);
    if (_results.hasClients) _results.jumpTo(0);
    unawaited(ref.read(pixivSearchProvider.notifier).discover(topic));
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
    _focus.unfocus();
    if (_results.hasClients) _results.jumpTo(0);
    unawaited(ref.read(pixivSearchProvider.notifier).submit(input.value));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pixivSearchProvider);
    final scheme = Theme.of(context).colorScheme;
    return AppGlassPage(
      showBackground: false,
      body: SafeArea(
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
                      const Text('Pixiv', style: AppTypography.displayTitle),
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
                              glassTransparent: true,
                              onPressed: () => _submit(_input.text),
                            ),
                          ],
                        ),
                      ),
                      if (_invalidInput)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            '请输入有效的 Pixiv 作品链接或 ID',
                            style: AppTypography.caption.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        _buildResults(context, state, constraints.maxWidth),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResults(
    BuildContext context,
    PixivSearchState state,
    double width,
  ) {
    const gutter = 16.0;
    const spacing = 12.0;
    const coverRatio = 4 / 3;
    final coverHeight = (width - 2 * gutter - spacing) / 2 / coverRatio;
    final text = MediaQuery.textScalerOf(context);
    final textHeight = text.scale(13) * 1.32 + text.scale(12) * 1.4 + 22;
    final scheme = Theme.of(context).colorScheme;
    final topic = state.topic ?? (state.query.isEmpty ? _lastTopic : null);
    final footer = state.error?.message ??
        (state.query.isNotEmpty && state.items.isEmpty && !state.loading
            ? '暂无符合条件的作品'
            : null);
    return CustomScrollView(
      controller: _results,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(gutter, 2, gutter, 12),
            child: topic == null
                ? Row(
                    children: [
                      const Expanded(
                        child: Text('搜索结果', style: AppTypography.sectionTitle),
                      ),
                      AppButton.text(
                        onPressed: () => _discover(_lastTopic),
                        child: const Text('返回发现'),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('发现', style: AppTypography.sectionTitle),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final option in PixivTopic.values)
                            AppChip(
                              key: ValueKey(option),
                              kind: AppChipKind.choice,
                              label: Text(option.label),
                              selected: option == topic,
                              onTap: () {
                                if (option != topic) _discover(option);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: gutter),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
              mainAxisExtent: coverHeight + textHeight,
            ),
            itemCount: state.items.length,
            itemBuilder: (context, index) {
              final item = state.items[index];
              return _ResultTile(
                key: ValueKey(item.id),
                item: item,
                coverRatio: coverRatio,
                onTap: () => _openArtwork(item.id),
              );
            },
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
                    semanticsLabel: topic == null ? '正在搜索' : '正在加载作品',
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

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    super.key,
    required this.item,
    required this.coverRatio,
    required this.onTap,
  });

  final PixivSearchHit item;
  final double coverRatio;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppColors.radiusCard);
    return AppSurface(
      borderRadius: radius,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: coverRatio,
              child: ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: PixivImage(uri: item.thumbnail, fit: BoxFit.cover),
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
  }
}
