import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/providers.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/app_version.dart';
import '../../data/models/release_info.dart';
import '../../data/repositories/update_repository.dart';
import 'widgets/release_notes_view.dart';

/// 「检测到新版本」弹窗的三个出口。
enum UpdateChoice {
  /// 下载当前版本的 APK 并拉起系统安装器。
  install,

  /// 只关掉这次提醒，下次启动还会弹。
  later,

  /// 跳过这个 tag，下次不再提醒（更新版本照常提醒）。
  skip,
}

/// 应用内提示「有新版」的唯一入口：弹窗 -> 按选择分流。
///
/// 启动检查（[UpdateGate]）与设置页的「检查新版本」都走这里；
/// 「跳过此版本」只写 tag，下次启动由调用方决定是否忽略。
Future<void> promptForRelease({
  required BuildContext context,
  required WidgetRef ref,
  required ReleaseInfo release,
  required AppVersion current,
}) async {
  final choice = await showUpdateDialog(
    context: context,
    release: release,
    current: current,
  );
  if (!context.mounted) return;
  switch (choice) {
    case null:
    case UpdateChoice.later:
      // 取消 = 下次启动还会提醒，不写任何状态。
      return;
    case UpdateChoice.skip:
      await ref
          .read(settingsProvider.notifier)
          .setSkippedReleaseTag(release.tag);
      if (!context.mounted) return;
      AppToast.show(
        context,
        '已跳过 ${release.versionLabel}，下次启动不再提醒',
        duration: const Duration(seconds: 3),
      );
      return;
    case UpdateChoice.install:
      await installRelease(context: context, ref: ref, release: release);
      return;
  }
}

/// 双皮肤「检测到新版本」弹窗：标题 + release 页 readme + 安装 / 取消 / 跳过此版本。
Future<UpdateChoice?> showUpdateDialog({
  required BuildContext context,
  required ReleaseInfo release,
  required AppVersion current,
}) {
  return AppDialog.show<UpdateChoice>(
    context: context,
    title: '检测到新版本',
    contentBuilder: (context) =>
        _ReleasePanel(release: release, current: current),
    actions: <AppDialogAction<UpdateChoice>>[
      const AppDialogAction<UpdateChoice>(
        label: '安装',
        result: UpdateChoice.install,
        primary: true,
      ),
      const AppDialogAction<UpdateChoice>(
        label: '取消',
        result: UpdateChoice.later,
      ),
      const AppDialogAction<UpdateChoice>(
        label: '跳过此版本',
        result: UpdateChoice.skip,
      ),
    ],
  );
}

final updateDownloadingProvider = StateProvider<bool>((ref) => false);

/// 下载任务由应用持有，关闭进度窗口后依然可以完成安装流程。
Future<void> installRelease({
  required BuildContext context,
  required WidgetRef ref,
  required ReleaseInfo release,
}) async {
  final busy = ref.read(updateDownloadingProvider.notifier);
  if (busy.state) {
    AppToast.show(context, '更新正在下载');
    return;
  }
  busy.state = true;
  final root = Navigator.of(context, rootNavigator: true);
  try {
    await _install(context, ref.read(updateRepositoryProvider), release, root);
  } finally {
    if (root.mounted) busy.state = false;
  }
}

Future<void> _install(
  BuildContext context,
  UpdateRepository repository,
  ReleaseInfo release,
  NavigatorState root,
) async {
  // atom 兜底没有附件信息：先按 tag 读一次 assets 面板，确认能装再下载。
  final asset = await repository.resolveApk(release);
  if (!context.mounted) return;
  if (asset == null) {
    final opened = await repository.openReleasePage(release);
    if (!context.mounted) return;
    AppToast.show(
      context,
      opened ? '没找到 APK 附件，已打开发布页' : '没找到 APK 附件，请到发布页手动下载',
      duration: const Duration(seconds: 4),
    );
    return;
  }

  final outcome = await _showDownloadDialog(
    context: context,
    repository: repository,
    release: release,
    asset: asset,
  );
  if (!root.mounted) return;
  final path = outcome.path;
  if (path == null) {
    final error = outcome.error;
    if (error != null) {
      AppToast.showError(
        root.context,
        '下载失败',
        error,
        duration: const Duration(seconds: 5),
      );
    }
    return;
  }

  final launched = await repository.installApk(path);
  if (!root.mounted) return;
  if (launched) {
    AppToast.show(root.context, '已启动安装器，按提示完成安装');
    return;
  }
  // 安装器拉不起来（常见于未授予「安装未知来源应用」）：退回发布页。
  await repository.openReleasePage(release);
  if (!root.mounted) return;
  AppToast.show(
    root.context,
    '安装包已下载，但没能拉起安装器；已打开发布页',
    duration: const Duration(seconds: 5),
  );
}

// ---------------------------------------------------------------------------
// 弹窗内容
// ---------------------------------------------------------------------------

/// 版本行 + release 页 readme。
class _ReleasePanel extends StatelessWidget {
  const _ReleasePanel({required this.release, required this.current});

  final ReleaseInfo release;
  final AppVersion current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxNotesHeight =
        (MediaQuery.sizeOf(context).height * 0.40).clamp(150.0, 420.0);
    final apk = release.apk;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          release.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodyStrong.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            ReleaseVersionBadge(
              label: release.versionLabel,
              highlighted: true,
            ),
            ReleaseVersionBadge(label: '当前 ${current.display}'),
            if (release.publishedLabel.isNotEmpty)
              ReleaseVersionBadge(label: release.publishedLabel),
            if (apk != null && apk.sizeText.isNotEmpty)
              ReleaseVersionBadge(label: apk.sizeText),
          ],
        ),
        const SizedBox(height: 12),
        Container(height: 1, color: scheme.outlineVariant),
        const SizedBox(height: 10),
        ReleaseNotesView(
          notes: release.notes,
          maxHeight: maxNotesHeight,
          emptyHint: '该版本没有写发布说明，点「安装」直接下载最新安装包',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 下载进度弹窗
// ---------------------------------------------------------------------------

/// 下载结果：成功带本地路径，失败带原因，取消两者都为空。
class _DownloadOutcome {
  const _DownloadOutcome.cancelled()
      : path = null,
        error = null;

  const _DownloadOutcome.completed(String this.path) : error = null;

  const _DownloadOutcome.failed(String this.error) : path = null;

  final String? path;
  final String? error;
}

Future<_DownloadOutcome> _showDownloadDialog({
  required BuildContext context,
  required UpdateRepository repository,
  required ReleaseInfo release,
  required ReleaseAsset asset,
}) async {
  final token = CancelToken();
  final progress = ValueNotifier<(int, int)>((0, 0));
  final result = Completer<_DownloadOutcome>();
  bool started = false;
  Future<void> start(BuildContext dialog) async {
    late final _DownloadOutcome outcome;
    try {
      final path = await repository.downloadApk(
        release,
        asset: asset,
        cancelToken: token,
        onProgress: (received, total) {
          if (!token.isCancelled) progress.value = (received, total);
        },
      );
      outcome = _DownloadOutcome.completed(path);
    } catch (error) {
      outcome = _DownloadOutcome.failed(
        error is ReleaseDownloadException ? error.message : error.toString(),
      );
    }
    if (!result.isCompleted) result.complete(outcome);
    if (dialog.mounted && ModalRoute.of(dialog)?.isCurrent == true) {
      Navigator.of(dialog).pop(true);
    }
  }

  final keep = await AppDialog.show<bool>(
    context: context,
    title: '下载更新 ${release.versionLabel}',
    barrierDismissible: false,
    contentBuilder: (dialog) {
      if (!started) {
        started = true;
        scheduleMicrotask(() => start(dialog));
      }
      return ValueListenableBuilder<(int, int)>(
        valueListenable: progress,
        builder: (_, data, child) {
          final (received, total) = data;
          final fraction =
              total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          String mb(int bytes) =>
              '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppProgressIndicator.linear(
                value: fraction,
                minHeight: 4,
                semanticsLabel: '更新包下载进度',
              ),
              const SizedBox(height: 10),
              Text(
                received == 0
                    ? '正在连接…'
                    : total > 0
                        ? '${mb(received)} / ${mb(total)}'
                        : mb(received),
                style: AppTypography.caption,
              ),
            ],
          );
        },
      );
    },
    actions: const [
      AppDialogAction(label: '取消', result: false),
      AppDialogAction(label: '后台下载', result: true, primary: true),
    ],
  );
  if (keep != true) {
    token.cancel('用户取消');
    return const _DownloadOutcome.cancelled();
  }
  return result.future;
}
