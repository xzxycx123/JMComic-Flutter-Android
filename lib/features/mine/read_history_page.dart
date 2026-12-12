import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/progress_store.dart';
import '../../data/local/settings_store.dart';
import '../pixiv/pixiv_reader_page.dart';
import '../home/widgets/cover_image.dart';
import '../home/widgets/feed_skeleton.dart';

/// 阅读历史：`progress:{albumId}:{chapterId}` 的账本视图，按最近阅读倒序。
final NotifierProvider<ReadingHistoryNotifier, List<ReadingHistoryEntry>>
    readingHistoryProvider =
    NotifierProvider<ReadingHistoryNotifier, List<ReadingHistoryEntry>>(
  ReadingHistoryNotifier.new,
);

class ReadingHistoryNotifier extends Notifier<List<ReadingHistoryEntry>> {
  @override
  List<ReadingHistoryEntry> build() =>
      ref.watch(progressStoreProvider).entries();

  void reload() => state = ref.read(progressStoreProvider).entries();

  Future<void> remove(ReadingHistoryEntry entry) async {
    await ref
        .read(progressStoreProvider)
        .remove(entry.albumId, entry.chapterId);
    reload();
  }

  Future<void> clear(List<ReadingHistoryEntry> entries) async {
    await ref.read(progressStoreProvider).removeEntries(entries);
    reload();
  }
}

class ReadHistoryPage extends ConsumerStatefulWidget {
  const ReadHistoryPage({super.key});

  @override
  ConsumerState<ReadHistoryPage> createState() => _ReadHistoryPageState();
}

class _ReadHistoryPageState extends ConsumerState<ReadHistoryPage> {
  String _source = '全部';

  @override
  void initState() {
    super.initState();
    // 从阅读器返回时进度会变，进页面就重读一次账本。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(readingHistoryProvider.notifier).reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = ref
        .watch(readingHistoryProvider)
        .where((entry) => _source == '全部' || entry.source == _source)
        .toList();

    return AppGlassPage(
      appBar: AppGlassAppBar(
        leading: AppIconButton(
          tooltip: '返回',
          icon: IconTheme(
            data: IconThemeData(color: scheme.onSurface),
            child: const SvgIcon(AppIcons.back, size: 22),
          ),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/mine'),
        ),
        title: const Text('阅读历史'),
        actions: <Widget>[
          if (entries.isNotEmpty)
            AppButton.text(
              onPressed: () => _confirmClear(entries),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
                textStyle: AppTypography.caption,
              ),
              child: const Text('清空'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: AppSegmentedControl<String>(
                segments: [
                  for (final label in ['全部', 'JM', 'Pixiv'])
                    AppSegment(
                      value: label,
                      label: Text(label, style: AppTypography.caption),
                    ),
                ],
                selected: _source,
                onChanged: (value) => setState(() => _source = value),
              ),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? const EmptyState(
                    illustration: AppIllustrations.emptySearch,
                    title: '还没有阅读记录',
                    description: '打开任意一本开始阅读，这里会记下读到第几页。',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    itemCount: entries.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return _HistoryTile(
                        entry: entry,
                        onTap: () => _openReader(entry),
                        onLongPress: () => _showEntryMenu(entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openReader(ReadingHistoryEntry entry) async {
    final settings = ref.read(settingsProvider);
    if (!(entry.isPixiv ? settings.pixivEnabled : settings.jmEnabled)) {
      AppToast.show(context, '请先在设置中启用 ${entry.source}');
      return;
    }
    final query = <String, String>{
      'album': entry.albumId,
      'chapter': entry.chapterId,
      'title': entry.progress.chapterTitle,
      'albumTitle': entry.progress.albumTitle,
      'page': '${entry.progress.page}',
    };
    await context.push(
      entry.isPixiv
          ? PixivReaderPage.location(entry.albumId, page: entry.progress.page)
          : '/reader?${Uri(queryParameters: query).query}',
    );
    if (mounted) ref.read(readingHistoryProvider.notifier).reload();
  }

  Future<void> _showEntryMenu(ReadingHistoryEntry entry) async {
    final action = await AppSheet.show<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AppListTile(
              title: Text(
                entry.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(entry.subtitle),
            ),
            const Divider(height: 1),
            AppListTile(
              leading: IconTheme(
                data: IconThemeData(color: Theme.of(context).colorScheme.error),
                child: const SvgIcon(AppIcons.trash, size: 20),
              ),
              title: Text(
                '删除这条记录',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () => Navigator.of(context).pop('remove'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action != 'remove' || !mounted) return;
    await ref.read(readingHistoryProvider.notifier).remove(entry);
    if (!mounted) return;
    AppToast.show(
      context,
      '已删除该条阅读记录',
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> _confirmClear(List<ReadingHistoryEntry> entries) async {
    final confirmed = await AppDialog.show<bool>(
      context: context,
      title: _source == '全部' ? '清空阅读历史' : '清空 $_source 阅读历史',
      message: '只清空「读到第几页」的记录，不影响收藏与下载。',
      actions: const <AppDialogAction<bool>>[
        AppDialogAction(label: '取消', result: false),
        AppDialogAction(
          label: '清空',
          result: true,
          primary: true,
          destructive: true,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    await ref.read(readingHistoryProvider.notifier).clear(entries);
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.onTap,
    required this.onLongPress,
  });

  final ReadingHistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = entry.progress;
    final radius = BorderRadius.circular(AppColors.radiusCard);
    final child = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 56,
          height: 76,
          child: entry.isPixiv
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Center(
                    child: SvgIllustration(
                      AppIcons.pixiv,
                      width: 32,
                      height: 32,
                    ),
                  ),
                )
              : CoverImage(albumId: entry.albumId, radius: 10),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                entry.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    AppTypography.bodyStrong.copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: 4),
              Text(
                '${entry.source} · ${entry.subtitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.micro
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: AppProgressIndicator.linear(
                  value: progress.ratio,
                  minHeight: 4,
                  backgroundColor: scheme.surfaceContainerHigh,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Text(
                    '${progress.percent}%',
                    style: AppTypography.micro.copyWith(color: scheme.primary),
                  ),
                  Expanded(
                    child: Text(
                      entry.displayTime,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.micro
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconTheme(
                    data: IconThemeData(color: scheme.onSurfaceVariant),
                    child: const SvgIcon(AppIcons.forward, size: 16),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    return AppSurface(
      kind: AppSurfaceKind.controlGroup,
      borderRadius: radius,
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      onLongPress: onLongPress,
      metalChild: Material(
        color: scheme.surfaceContainer,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: radius,
          child: Padding(padding: const EdgeInsets.all(10), child: child),
        ),
      ),
      child: child,
    );
  }
}
