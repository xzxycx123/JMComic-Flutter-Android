import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/icons/app_images.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/models/download_record.dart';
import '../../data/local/settings_store.dart';
import '../download/download_providers.dart';
import '../pdf/pdf_viewer_page.dart';

class CachePage extends ConsumerWidget {
  const CachePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref
        .watch(downloadRecordsProvider)
        .where((item) => item.isOpenable && item.openUri != null)
        .toList(growable: false);
    return AppGlassPage(
      appBar: AppGlassAppBar(
        title: const Text('缓存内容'),
        leading: AppIconButton(
          tooltip: '返回',
          icon: const SvgIcon(AppIcons.back, size: 22),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/mine'),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: books.isEmpty
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(AppImages.rocket, width: 104, height: 104),
                        const SizedBox(height: 16),
                        const Text('暂无缓存内容', style: AppTypography.sectionTitle),
                        const SizedBox(height: 16),
                        AppButton(
                          label: '前往下载',
                          onPressed: () => context.push(
                            ref.read(settingsProvider).jmEnabled
                                ? '/download'
                                : '/mine/settings/jm',
                          ),
                        ),
                      ],
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      const gap = 14.0;
                      final width = (box.maxWidth - 32 - gap) / 2;
                      final scaler = MediaQuery.textScalerOf(context);
                      final titleHeight = 2 *
                          scaler.scale(AppTypography.bodyStrong.fontSize!) *
                          1.6;
                      final footerHeight = scaler.scale(14) * 1.5 + 28;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: gap,
                          mainAxisSpacing: 16,
                          mainAxisExtent:
                              width * 1.22 + titleHeight + footerHeight + 10,
                        ),
                        itemCount: books.length,
                        itemBuilder: (_, index) => _BookTile(
                          key: ValueKey(books[index].workId),
                          book: books[index],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _BookTile extends ConsumerWidget {
  const _BookTile({super.key, required this.book});
  final DownloadRecord book;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppDialog.show<bool>(
      context: context,
      title: '移除缓存记录',
      message: '仅从书架和下载列表移除《${book.displayTitle}》的记录，保留已导出的 PDF 文件。',
      actions: const [
        AppDialogAction(label: '取消', result: false),
        AppDialogAction(
          label: '移除',
          result: true,
          primary: true,
          destructive: true,
        ),
      ],
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(downloadRepositoryProvider).remove(book.workId);
    } catch (error) {
      if (context.mounted) AppToast.showError(context, '移除失败', error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    return InkWell(
      borderRadius: radius,
      onTap: () => context.push(
        PdfViewerArgs(uri: book.openUri!, title: book.displayTitle).route,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    scheme.primaryContainer,
                    scheme.surfaceContainerHigh,
                  ],
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 10,
                    top: 0,
                    bottom: 0,
                    child: VerticalDivider(
                      width: 1,
                      color: scheme.onPrimaryContainer.withValues(alpha: .14),
                    ),
                  ),
                  SvgIcon(
                    AppIcons.bookOpen,
                    size: 44,
                    color: scheme.onPrimaryContainer.withValues(alpha: .6),
                  ),
                  Positioned(
                    left: 18,
                    right: 8,
                    bottom: 10,
                    child: Text(
                      'JM${book.albumId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.micro
                          .copyWith(color: scheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            book.displayTitle,
            style: AppTypography.bodyStrong,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${book.pageCount} 页',
                  style: AppTypography.caption
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              AppIconButton(
                tooltip: '移除记录',
                icon: const SvgIcon(AppIcons.trash, size: 18),
                onPressed: () => _remove(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
