import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/config/app_config.dart';
import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../core/utils/file_names.dart';
import '../../data/local/settings_store.dart';
import '../download/download_providers.dart';
import '../home/widgets/section_header.dart';
import '../update/update_dialog.dart';
import '../update/update_providers.dart';
import 'app_license.dart';
import 'settings_widgets.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final update = ref.watch(updateCheckProvider);
    final downloading = ref.watch(updateDownloadingProvider);
    return SettingsFrame(
      title: '全部设置',
      children: [
        const PlatformSettingsCards(),
        const SizedBox(height: 12),
        const SectionHeader(title: '外观'),
        AppSettingsGroup(
          children: [
            AppPopover<AppInterfaceStyle>(
              icon: AppIcons.theme,
              title: '界面材质',
              value: settings.interfaceStyle,
              options: {
                for (final item in AppInterfaceStyle.values) item: item.label,
              },
              onSelected: notifier.setInterfaceStyle,
            ),
            AppPopover<AppThemeMode>(
              icon: AppIcons.eye,
              title: '明暗模式',
              value: settings.themeMode,
              options: {
                for (final item in AppThemeMode.values) item: item.label,
              },
              onSelected: notifier.setThemeMode,
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: '阅读'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.pageMode,
              title: '翻页动画',
              trailing: AppSwitch.adaptive(
                value: settings.pageTurnAnimation,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .setPageTurnAnimation(value),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: '存储'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.bookOpen,
              title: '缓存内容',
              onTap: () => context.push('/mine/cache'),
            ),
            AppSettingsTile(
              icon: AppIcons.folder,
              title: '保存图片目录',
              value: settings.saveImagePath,
              onTap: () => _editSaveImagePath(settings.saveImagePath),
            ),
            AppSettingsTile(
              icon: AppIcons.trash,
              title: '清理临时文件',
              onTap: _clearTemp,
            ),
            AppSettingsTile(
              icon: AppIcons.close,
              title: '清理封面缓存',
              onTap: _clearImageCache,
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: '更新'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.refresh,
              title: '自动检查更新',
              trailing: AppSwitch.adaptive(
                value: settings.autoUpdateCheck,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .setAutoUpdateCheck(value),
              ),
            ),
            AppSettingsTile(
              icon: AppIcons.download,
              title: '检查新版本',
              value: downloading ? '后台下载中…' : update.summary,
              busy: downloading || update.checking,
              onTap: _checkUpdate,
            ),
            AppSettingsTile(
              icon: AppIcons.check,
              title: '当前版本',
              value: update.currentVersion.isKnown
                  ? update.currentVersion.display
                  : 'v${AppConfig.appVersion}',
            ),
            if (settings.skippedReleaseTag.isNotEmpty)
              AppSettingsTile(
                icon: AppIcons.close,
                title: '已跳过 ${settings.skippedReleaseTag}',
                value: '点此恢复提醒',
                onTap: _clearSkippedRelease,
              ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: '应用信息'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.check,
              title: '关于应用',
              onTap: () => context.push('/mine/about'),
            ),
            AppSettingsTile(
              icon: AppIcons.bookOpen,
              title: '开源许可',
              onTap: () => showAppLicense(context),
            ),
            AppSettingsTile(
              icon: AppIcons.list,
              title: '第三方开源许可',
              onTap: () => showLicensePage(
                context: context,
                applicationName: AppConfig.appName,
                applicationVersion: update.currentVersion.isKnown
                    ? update.currentVersion.display
                    : 'v${AppConfig.appVersion}',
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _showToast(String message) {
    if (!mounted) return;
    AppToast.show(context, message, duration: const Duration(seconds: 4));
  }

  /// 阅读器「下载当页图片」的保存目录：默认 `Pictures/JMComicDownloader/`，清空即回落默认。
  Future<void> _editSaveImagePath(String current) async {
    var text = current;
    final value = await AppDialog.show<String>(
      context: context,
      title: '保存图片目录',
      contentBuilder: (_) => _SavePathField(
        initialValue: current,
        onChanged: (value) => text = value,
      ),
      actions: <AppDialogAction<String>>[
        const AppDialogAction(label: '取消'),
        AppDialogAction(
          label: '保存',
          primary: true,
          resultBuilder: () => normalizeSaveDir(text),
        ),
      ],
    );
    if (value == null || !mounted) return;
    await ref.read(settingsProvider.notifier).setSaveImagePath(value);
    _showToast('保存目录：$value');
  }

  /// 手动检查更新：有新版就弹「检测到新版本」（用户主动点的，无视跳过记录）。
  Future<void> _checkUpdate() async {
    final state = await ref.read(updateCheckProvider.notifier).check();
    if (!mounted) return;
    final release = state.release;
    if (release == null) {
      if (state.phase == UpdatePhase.failed) {
        AppToast.showError(context, '检查失败', state.message);
      } else {
        _showToast('已是最新版本 ${state.currentVersion.display}');
      }
      return;
    }
    await promptForRelease(
      context: context,
      ref: ref,
      release: release,
      current: state.currentVersion,
    );
  }

  /// 取消「跳过此版本」，下次启动恢复提醒。
  Future<void> _clearSkippedRelease() async {
    await ref.read(updateCheckProvider.notifier).clearSkipped();
    _showToast('已恢复更新提醒');
  }

  Future<void> _clearTemp() async {
    if (ref.read(updateDownloadingProvider) ||
        ref.read(activeDownloadCountProvider) > 0) {
      _showToast('下载完成后再清理临时文件');
      return;
    }
    try {
      final cache = await getTemporaryDirectory();
      final workRoot =
          Directory('${cache.path}${Platform.pathSeparator}jm-pdf');
      var removed = 0;
      if (workRoot.existsSync()) {
        for (final entity in workRoot.listSync()) {
          entity.deleteSync(recursive: true);
          removed++;
        }
      }
      // 顺带清掉没装成的更新包（jm-update/）。
      await ref.read(updateRepositoryProvider).clearDownloads();
      _showToast('已清理 $removed 个临时目录');
    } catch (error) {
      if (mounted) AppToast.showError(context, '清理失败', error);
    }
  }

  Future<void> _clearImageCache() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    _showToast('封面缓存已清理');
  }
}

/// 保存图片目录输入框（对话框内容）。
class _SavePathField extends StatefulWidget {
  const _SavePathField({required this.initialValue, required this.onChanged});

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_SavePathField> createState() => _SavePathFieldState();
}

class _SavePathFieldState extends State<_SavePathField> {
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppTextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: defaultSaveImageDir,
          helperText: Platform.isAndroid
              ? '输入以 Pictures、DCIM、Download 或 Documents 开头的路径'
              : null,
          helperMaxLines: 2,
        ),
        onChanged: widget.onChanged,
      );
}
