import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import '../../data/sources/app_platform_channel.dart';
import '../../data/sources/pixiv_hibi_client.dart';
import '../../data/sources/pixiv_image_mirror.dart';
import '../home/widgets/section_header.dart';

import '../mine/settings_widgets.dart';

class PixivSettingsPage extends StatelessWidget {
  const PixivSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => Theme(
        data: AppTheme.pixiv(
          Theme.of(context).brightness,
          context.interfaceStyle,
        ),
        child: const SettingsFrame(
          title: 'Pixiv 设置',
          children: [PixivSettingsSection()],
        ),
      );
}

class PixivSettingsSection extends ConsumerStatefulWidget {
  const PixivSettingsSection({super.key});

  @override
  ConsumerState<PixivSettingsSection> createState() =>
      _PixivSettingsSectionState();
}

class _PixivSettingsSectionState extends ConsumerState<PixivSettingsSection> {
  final _requests = CancelToken();
  final _baseInput = TextEditingController();
  List<PixivProbeResult> _images = const [];
  List<PixivProbeResult> _metadata = const [];
  bool _scanningImages = false;
  bool _scanningMetadata = false;

  @override
  void dispose() {
    _requests.cancel();
    _baseInput.dispose();
    super.dispose();
  }

  Future<void> _openContentSettings() async {
    final dark = Theme.of(context).brightness == Brightness.dark;
    try {
      final level = await ref
          .read(appPlatformChannelProvider)
          .openPixivViewerSettings(dark: dark);
      if (!mounted ||
          level == null ||
          level == ref.read(settingsProvider).pixivContent) {
        return;
      }
      await ref.read(settingsProvider.notifier).setPixivContent(level);
      if (mounted) AppToast.show(context, '内容分级已更新为${level.enabledLabel}');
      return;
    } on MissingPluginException {
      // Desktop hosts may not provide an embedded WebView.
    } on PlatformException {
      // The Android System WebView may have been disabled.
    }
    if (!mounted) return;
    await Clipboard.setData(
      const ClipboardData(text: AppPlatformChannel.pixivViewerSettingsUrl),
    );
    if (mounted) {
      AppToast.show(context, 'Pixiv Viewer 设置链接已复制');
    }
  }

  Future<void> _probe({required bool images}) async {
    setState(() {
      if (images) {
        _scanningImages = true;
      } else {
        _scanningMetadata = true;
      }
    });
    try {
      final results = await (images
          ? ref.read(pixivImageMirrorProvider).probe(cancelToken: _requests)
          : ref
              .read(pixivRepositoryProvider)
              .probeMetadata(cancelToken: _requests));
      if (!mounted) return;
      setState(() {
        if (images) {
          _images = [...results]..sort((a, b) {
              if ((a.failure == null) != (b.failure == null)) {
                return a.failure == null ? -1 : 1;
              }
              return a.latency.compareTo(b.latency);
            });
        } else {
          _metadata = results;
        }
      });
    } on DioException catch (error) {
      if (mounted && !CancelToken.isCancel(error)) {
        AppToast.show(context, 'Pixiv 线路检测失败', useGlassToast: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          if (images) {
            _scanningImages = false;
          } else {
            _scanningMetadata = false;
          }
        });
      }
    }
  }

  Future<void> _editBase(String current) async {
    _baseInput.text = current;
    final value = await AppDialog.show<String>(
      context: context,
      title: '自定义资料接口',
      contentBuilder: (_) => AppTextField(
        controller: _baseInput,
        decoration: const InputDecoration(hintText: 'HTTPS HibiAPI 基址'),
        keyboardType: TextInputType.url,
      ),
      actions: [
        const AppDialogAction(label: '取消'),
        AppDialogAction(
          label: '保存',
          primary: true,
          resultBuilder: () => _baseInput.text.trim(),
        ),
      ],
    );
    if (!mounted || value == null) return;
    if (value.isNotEmpty && PixivHibiClient.parseBase(value) == null) {
      AppToast.show(context, '请输入有效的 HTTPS 基址', useGlassToast: true);
      return;
    }
    await ref.read(settingsProvider.notifier).setPixivMetadataBase(value);
  }

  Future<void> _clearCache() async {
    try {
      await ref.read(pixivRepositoryProvider).listCache?.clear();
      await ref.read(pixivImageCacheProvider).clear();
      if (mounted) {
        AppToast.show(
          context,
          '已清理 Pixiv 图片缓存',
          icon: AppIcons.check,
          useGlassToast: true,
        );
      }
    } catch (_) {
      if (mounted) {
        AppToast.show(context, 'Pixiv 图片缓存清理失败', useGlassToast: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final hosts = {
      '': '自动回退',
      for (final route in PixivImageMirror.routes)
        route.host: route.label ?? route.host,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: '基础设置'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.bookOpen,
              title: '启用 Pixiv',
              trailing: AppSwitch.adaptive(
                value: settings.pixivEnabled,
                onChanged: notifier.setPixivEnabled,
              ),
            ),
          ],
        ),
        if (settings.pixivEnabled) ...[
          const SizedBox(height: 8),
          const SectionHeader(title: '内容偏好'),
          AppSettingsGroup(
            children: [
              AppSettingsTile(
                icon: AppIcons.settings,
                title: 'R18 / R18G',
                value: settings.pixivContent.enabledLabel,
                onTap: _openContentSettings,
              ),
              if (settings.pixivContent != PixivContentLevel.allAges) ...[
                AppSettingsTile(
                  icon: AppIcons.eyeOff,
                  title: '仅显示全年龄作品',
                  value: '当前使用 Viewer 资料和镜像图床',
                  valueMaxLines: 2,
                  onTap: () =>
                      notifier.setPixivContent(PixivContentLevel.allAges),
                ),
              ],
            ],
          ),
          if (settings.pixivContent == PixivContentLevel.allAges) ...[
            const SizedBox(height: 8),
            const SectionHeader(title: '资料来源'),
            AppSettingsGroup(
              children: [
                AppPopover<PixivApiSource>(
                  icon: AppIcons.settings,
                  title: 'Pixiv 资料线路',
                  value: settings.pixivApiSource,
                  options: {
                    for (final source in PixivApiSource.values)
                      source: source.label,
                  },
                  onSelected: notifier.setPixivApiSource,
                ),
                AppSettingsTile(
                  icon: AppIcons.forward,
                  title: '自定义资料接口',
                  value: settings.pixivMetadataBase.isEmpty
                      ? '使用内置国内线路'
                      : settings.pixivMetadataBase,
                  onTap: () => _editBase(settings.pixivMetadataBase),
                ),
                AppSettingsTile(
                  icon: AppIcons.refresh,
                  title: '资料站点状态',
                  busy: _scanningMetadata,
                  onTap: () => _probe(images: false),
                ),
                for (final result in _metadata) _status(result),
              ],
            ),
            const SizedBox(height: 8),
            const SectionHeader(title: '图片线路'),
            AppSettingsGroup(
              children: [
                AppPopover<String>(
                  icon: AppIcons.photo,
                  title: 'Pixiv 图床',
                  value: hosts.containsKey(settings.pixivMirrorHost)
                      ? settings.pixivMirrorHost
                      : '',
                  options: hosts,
                  onSelected: notifier.setPixivMirrorHost,
                ),
                AppSettingsTile(
                  icon: AppIcons.search,
                  title: '图床镜像测速',
                  busy: _scanningImages,
                  onTap: () => _probe(images: true),
                ),
                for (final result in _images)
                  _status(
                    result,
                    onTap: result.failure == null && result.host != null
                        ? () => notifier.setPixivMirrorHost(result.host!)
                        : null,
                    selected: result.host == settings.pixivMirrorHost,
                  ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 8),
        const SectionHeader(title: '缓存管理'),
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.trash,
              title: '清理 Pixiv 图片缓存',
              value: '磁盘上限 128 MiB',
              onTap: _clearCache,
            ),
          ],
        ),
      ],
    );
  }

  Widget _status(
    PixivProbeResult result, {
    VoidCallback? onTap,
    bool selected = false,
  }) =>
      AppSettingsTile(
        icon: result.failure == null ? AppIcons.check : AppIcons.alert,
        title: result.label,
        value:
            '${result.failure ?? '可用'} · ${result.latency.inMilliseconds} ms',
        trailing: selected ? const SvgIcon(AppIcons.check, size: 16) : null,
        onTap: onTap,
      );
}
