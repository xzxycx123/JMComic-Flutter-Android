import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/providers.dart';
import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../core/utils/host_normalizer.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/jm_host_entry.dart';
import '../../data/repositories/session_repository.dart';
import '../../data/sources/jm_host_probe.dart';
import '../collect/collect_providers.dart';
import '../collect/favorites_sync.dart';
import '../download/download_providers.dart';
import '../home/widgets/section_header.dart';
import '../reader/reader_mode.dart';
import 'settings_widgets.dart';

class JmSettingsPage extends ConsumerStatefulWidget {
  const JmSettingsPage({super.key});
  @override
  ConsumerState<JmSettingsPage> createState() => _JmSettingsPageState();
}

class _JmSettingsPageState extends ConsumerState<JmSettingsPage> {
  bool _busy = false;
  bool _probing = false;
  List<JmHostProbeResult> _probeResults = const <JmHostProbeResult>[];
  String _reportSummary = '';

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final session = ref.watch(sessionProvider);
    final records = ref.watch(downloadRecordsProvider);

    final account = ref.watch(accountSessionProvider).valueOrNull;
    final signedIn = account?.isLoggedIn ?? false;
    final sync = ref.watch(favoritesSyncProvider);
    final lastSync = account?.lastSyncAt ?? 0;
    final lastTime = lastSync > 0
        ? DateTime.fromMillisecondsSinceEpoch(lastSync)
            .toString()
            .substring(0, 16)
        : '未同步';
    return SettingsFrame(
      title: 'JM 设置',
      children: [
        AppSettingsGroup(
          children: [
            AppSettingsTile(
              icon: AppIcons.home,
              title: '启用 JM',
              trailing: AppSwitch.adaptive(
                value: settings.jmEnabled,
                semanticLabel: '启用 JM',
                onChanged: ref.read(settingsProvider.notifier).setJmEnabled,
              ),
            ),
          ],
        ),
        if (settings.jmEnabled) ...[
          const SectionHeader(title: '账号管理'),
          AppSettingsGroup(
            children: [
              AppSettingsTile(
                icon: AppIcons.user,
                title: signedIn
                    ? '退出登录'
                    : (account?.needsLogin == true ? '重新登录' : '登录'),
                value: signedIn ? account!.username : null,
                onTap: signedIn ? _confirmLogout : () => context.push('/login'),
              ),
              AppSettingsTile(
                icon: AppIcons.user,
                title: '记住密码',
                trailing: AppSwitch.adaptive(
                  semanticLabel: '记住密码',
                  value: settings.rememberPassword,
                  onChanged: (value) => _setRememberPassword(value),
                ),
              ),
              AppSettingsTile(
                icon: AppIcons.trash,
                title: '清除已保存的密码',
                onTap: _clearSavedPassword,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const SectionHeader(title: '收藏管理'),
          AppSettingsGroup(
            children: [
              if (signedIn) ...[
                AppSettingsTile(
                  icon: AppIcons.star,
                  title: '收藏额度',
                  value:
                      '${account!.favoritesCount}${account.favoritesMax > 0 ? ' / ${account.favoritesMax}' : ''}${account.atLimit ? ' · 已满' : account.nearLimit ? ' · 接近上限' : ''}',
                ),
                AppSettingsTile(
                  icon: AppIcons.refresh,
                  title: '同步收藏',
                  value: sync.busy
                      ? '同步中…'
                      : sync.lastError != null
                          ? '上次同步失败'
                          : lastTime,
                  busy: sync.busy,
                  onTap: _syncFavorites,
                ),
              ] else
                AppSettingsTile(
                  icon: AppIcons.refresh,
                  title: '同步收藏',
                  value: '请先登录',
                  onTap: () => context.push('/login'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const SectionHeader(title: '漫画阅读'),
          AppSettingsGroup(
            children: [
              AppPopover<ReaderMode>(
                icon: AppIcons.bookOpen,
                title: '默认阅读模式',
                value: ReaderMode.fromCode(settings.defaultReaderMode),
                options: {
                  for (final mode in ReaderMode.values) mode: mode.label,
                },
                onSelected: (mode) => ref
                    .read(settingsProvider.notifier)
                    .setDefaultReaderMode(mode.code),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const SectionHeader(title: '网络线路'),
          AppSettingsGroup(
            children: [
              AppSettingsTile(
                icon: AppIcons.refresh,
                title: '当前 API 线路',
                value: session.valueOrNull?.apiHost ?? '探测中',
              ),
              AppSettingsTile(
                icon: AppIcons.download,
                title: '当前图床',
                value: session.valueOrNull?.displayImageHost ?? '未获取',
              ),
              AppSettingsTile(
                icon: AppIcons.check,
                title: '线路详情',
                onTap: () => AppDialog.show<void>(
                  context: context,
                  title: '线路详情',
                  message:
                      'API  ${session.valueOrNull?.apiHost ?? '探测中'}\n图床  ${session.valueOrNull?.displayImageHost ?? '未获取'}\n接口版本  ${session.valueOrNull?.appVersion ?? '未获取'}',
                  actions: const [
                    AppDialogAction<void>(label: '知道了', primary: true),
                  ],
                ),
              ),
              AppSettingsTile(
                icon: AppIcons.settings,
                title: '自动切换线路',
                trailing: AppSwitch.adaptive(
                  value: settings.autoSwitchHost,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setAutoSwitchHost(value),
                ),
              ),
              AppSettingsTile(
                icon: AppIcons.refresh,
                title: '重新探测线路',
                value: _reportSummary,
                busy: _busy,
                onTap: _rediscover,
              ),
              AppSettingsTile(
                icon: AppIcons.search,
                title: '线路测速',
                value: _probeResults.isEmpty
                    ? null
                    : '${_probeResults.where((item) => item.kind == JmHostKind.api && item.ok).length}'
                        '/${_probeResults.where((item) => item.kind == JmHostKind.api).length} 可用',
                busy: _probing,
                onTap: _probeLines,
              ),
              if (_probeResults.isNotEmpty)
                _LineStatusList(results: _probeResults),
              AppSettingsTile(
                icon: AppIcons.forward,
                title: '手动填写域名',
                value: ref.watch(sessionRepositoryProvider).manualHost,
                onTap: _editManualHost,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const SectionHeader(title: '下载管理'),
          AppSettingsGroup(
            children: [
              AppSettingsTile(
                icon: AppIcons.folder,
                title: '默认下载目录',
                value: 'Documents/JMComics',
                onTap: _showLocation,
              ),
              AppSettingsTile(
                icon: AppIcons.share,
                title: '导出下载记录',
                value: '${records.length} 条',
                onTap: _exportRecords,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _syncFavorites() async {
    final report = await ref.read(favoritesSyncProvider.notifier).syncNow();
    if (!mounted) return;
    if (report == null) {
      final error = ref.read(favoritesSyncProvider).lastError ?? '未知错误';
      AppToast.showError(context, '同步失败', error);
      return;
    }
    AppToast.show(
      context,
      '同步完成：云端 ${report.serverCount} 本 · 拉回 ${report.addedToLocal} 本'
      ' · 上传 ${report.pushed} 本',
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await AppDialog.show<bool>(
      context: context,
      title: '退出登录',
      message: '退出后收藏仍保留在本机，但不会再同步到账号。',
      actions: const <AppDialogAction<bool>>[
        AppDialogAction(label: '取消', result: false),
        AppDialogAction(
          label: '退出',
          result: true,
          primary: true,
          destructive: true,
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    await ref.read(accountSessionProvider.notifier).logout();
  }

  /// 关闭时顺手清掉已保存的密码，避免「关了却还能自动登」。
  Future<void> _setRememberPassword(bool value) async {
    await ref.read(settingsProvider.notifier).setRememberPassword(value);
    if (!value) await ref.read(authRepositoryProvider).forgetPassword();
  }

  void _showToast(String message) {
    if (!mounted) return;
    AppToast.show(context, message, duration: const Duration(seconds: 4));
  }

  Future<void> _clearSavedPassword() async {
    await ref.read(authRepositoryProvider).forgetPassword();
    _showToast('已清除保存的密码');
  }

  Future<void> _rediscover() async {
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final repository = ref.read(sessionRepositoryProvider);
      await repository.rediscover();
      // 仓储持有的是旧的 JmApi 实例，必须一起作废，否则回首页仍是旧线路。
      container.invalidate(jmBootstrapProvider);
      container.invalidate(homeRepositoryProvider);
      if (!mounted) return;
      final report = repository.lastReport;
      setState(() => _reportSummary = report?.summary ?? '');
      _showToast('线路已刷新：${repository.current.apiHost}');
    } catch (error) {
      if (mounted) AppToast.showError(context, '重新探测失败', error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 全量测速：所有已知 API 线路 + 图床跑一遍，结果直接列在设置页。
  Future<void> _probeLines() async {
    setState(() => _probing = true);
    try {
      final report = await ref.read(sessionRepositoryProvider).probeAll();
      if (!mounted) return;
      setState(() {
        _probeResults = report.probes;
        _reportSummary = report.summary;
      });
      _showToast('测速完成：${report.message}');
    } catch (error) {
      if (mounted) AppToast.showError(context, '测速失败', error);
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _editManualHost() async {
    final current = ref.read(sessionRepositoryProvider).manualHost;
    var text = current;
    final value = await AppDialog.show<String>(
      context: context,
      title: '手动填写域名',
      contentBuilder: (_) => _ManualHostField(
        initialValue: current,
        onChanged: (value) => text = value,
      ),
      actions: <AppDialogAction<String>>[
        const AppDialogAction(label: '取消'),
        AppDialogAction(
          label: '保存',
          primary: true,
          resultBuilder: () => text.trim(),
        ),
      ],
    );
    if (value == null || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    await ref.read(sessionRepositoryProvider).setManualHost(value);
    container.invalidate(jmBootstrapProvider);
    _showToast(value.isEmpty ? '已清除手动域名' : '已保存：$value');
  }

  Future<void> _showLocation() async {
    final location =
        await ref.read(downloadRepositoryProvider).describeLocation();
    _showToast('导出目录：$location');
  }

  Future<void> _exportRecords() async {
    final records = ref.read(downloadRecordsProvider);
    final payload =
        records.map((record) => record.toJson()).toList(growable: false);
    await Clipboard.setData(ClipboardData(text: payload.toString()));
    _showToast('已复制 ${records.length} 条记录到剪贴板');
  }
}

class _ManualHostField extends StatefulWidget {
  const _ManualHostField({required this.initialValue, required this.onChanged});

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_ManualHostField> createState() => _ManualHostFieldState();
}

class _ManualHostFieldState extends State<_ManualHostField> {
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
        decoration: const InputDecoration(hintText: '如 www.cdnutc.cc'),
        onChanged: widget.onChanged,
      );
}

/// 测速结果列表：ok 按延迟升序排在前面，失败给出原因（超时 / TLS / 人机校验…）。
class _LineStatusList extends StatelessWidget {
  const _LineStatusList({required this.results});

  final List<JmHostProbeResult> results;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final api = results.where((item) => item.kind == JmHostKind.api).toList()
      ..sort((a, b) {
        if (a.ok != b.ok) return a.ok ? -1 : 1;
        return a.latencyMs.compareTo(b.latencyMs);
      });
    if (api.isEmpty) return const SizedBox.shrink();

    final radius = BorderRadius.circular(AppColors.radiusCard);
    final content = Column(
      children: <Widget>[
        for (final item in api)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: <Widget>[
                IconTheme(
                  data: IconThemeData(
                    color: item.ok ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  child: SvgIcon(
                    item.ok ? AppIcons.check : AppIcons.close,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        AppTypography.caption.copyWith(color: scheme.onSurface),
                  ),
                ),
                if (isDomesticHost(item.host))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: AppBadge(
                      label: const Text('国内', style: AppTypography.micro),
                      color: scheme.primary,
                      metalChild: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '国内',
                          style: AppTypography.micro
                              .copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ),
                  ),
                Text(
                  item.ok
                      ? '${item.latencyMs}ms'
                      : SessionRepository.statusLabel(item.status),
                  style: AppTypography.caption.copyWith(
                    color: item.ok ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (context.isLiquidGlass) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: content,
      );
    }
    return AppSurface(
      kind: AppSurfaceKind.controlGroup,
      borderRadius: radius,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      metalDecoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: radius,
      ),
      child: content,
    );
  }
}
