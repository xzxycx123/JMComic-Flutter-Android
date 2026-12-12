import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../core/utils/file_names.dart';
import '../models/pixiv_artwork.dart';
import 'hive_init.dart';

/// 外观模式（默认浅色，不是跟随系统）。
enum AppThemeMode {
  light('light', '浅色'),
  dark('dark', '深色'),
  system('system', '跟随系统');

  const AppThemeMode(this.code, this.label);

  final String code;
  final String label;

  ThemeMode get themeMode => switch (this) {
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
        AppThemeMode.system => ThemeMode.system,
      };

  static AppThemeMode fromCode(String? code) {
    for (final mode in AppThemeMode.values) {
      if (mode.code == code) return mode;
    }
    return AppThemeMode.light;
  }
}

/// 界面材质（与浅色 / 深色模式独立，默认为 material）。
enum AppInterfaceStyle {
  metal('metal', 'material', '经典 material 界面与悬浮 Dock'),
  liquidGlass('liquidGlass', 'Liquid Glass', 'iOS 27同款 液态玻璃、折射与动态光影');

  const AppInterfaceStyle(this.code, this.label, this.description);

  final String code;
  final String label;
  final String description;

  static AppInterfaceStyle fromCode(String? code) {
    for (final style in AppInterfaceStyle.values) {
      if (style.code == code) return style;
    }
    return AppInterfaceStyle.metal;
  }
}

/// 应用设置（界面材质、明暗模式、阅读与网络偏好）。
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.light,
    this.interfaceStyle = AppInterfaceStyle.metal,
    this.defaultReaderMode = 'paged',
    this.pageTurnAnimation = true,
    this.autoSwitchHost = true,
    this.rememberPassword = true,
    this.saveImagePath = defaultSaveImageDir,
    this.autoUpdateCheck = true,
    this.skippedReleaseTag = '',
    this.jmEnabled = true,
    this.pixivEnabled = true,
    this.pixivContent = PixivContentLevel.allAges,
    this.pixivApiSource = PixivApiSource.auto,
    this.pixivMetadataBase = '',
    this.pixivMirrorHost = '',
  });

  final AppThemeMode themeMode;
  final AppInterfaceStyle interfaceStyle;

  /// 'paged'（左右翻页） / 'vertical'（上下滚动）。
  final String defaultReaderMode;
  final bool pageTurnAnimation;
  final bool autoSwitchHost;

  /// 记住密码（系统密钥库）+ cookie 失效时自动重登。默认开：不然退出 App 就掉登录。
  final bool rememberPassword;

  /// 阅读器「下载当页图片」的保存目录（相对公共存储，默认 `Pictures/JMComicDownloader/`）。
  final String saveImagePath;

  /// 启动时自动检查 GitHub 发布页有没有新版本（默认开）。
  final bool autoUpdateCheck;

  /// 用户点过「跳过此版本」的 tag；下次同 tag 不再弹窗，新版本来照常提醒。
  final String skippedReleaseTag;
  final bool jmEnabled;
  final bool pixivEnabled;
  final PixivContentLevel pixivContent;
  final PixivApiSource pixivApiSource;
  final String pixivMetadataBase;
  final String pixivMirrorHost;

  AppSettings copyWith({
    AppThemeMode? themeMode,
    AppInterfaceStyle? interfaceStyle,
    String? defaultReaderMode,
    bool? pageTurnAnimation,
    bool? autoSwitchHost,
    bool? rememberPassword,
    String? saveImagePath,
    bool? autoUpdateCheck,
    String? skippedReleaseTag,
    bool? jmEnabled,
    bool? pixivEnabled,
    PixivContentLevel? pixivContent,
    PixivApiSource? pixivApiSource,
    String? pixivMetadataBase,
    String? pixivMirrorHost,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        interfaceStyle: interfaceStyle ?? this.interfaceStyle,
        defaultReaderMode: defaultReaderMode ?? this.defaultReaderMode,
        pageTurnAnimation: pageTurnAnimation ?? this.pageTurnAnimation,
        autoSwitchHost: autoSwitchHost ?? this.autoSwitchHost,
        rememberPassword: rememberPassword ?? this.rememberPassword,
        saveImagePath: saveImagePath ?? this.saveImagePath,
        autoUpdateCheck: autoUpdateCheck ?? this.autoUpdateCheck,
        skippedReleaseTag: skippedReleaseTag ?? this.skippedReleaseTag,
        jmEnabled: jmEnabled ?? this.jmEnabled,
        pixivEnabled: pixivEnabled ?? this.pixivEnabled,
        pixivContent: pixivContent ?? this.pixivContent,
        pixivApiSource: pixivApiSource ?? this.pixivApiSource,
        pixivMetadataBase: pixivMetadataBase ?? this.pixivMetadataBase,
        pixivMirrorHost: pixivMirrorHost ?? this.pixivMirrorHost,
      );
}

/// 设置读写（Hive 同步 API，UI 层通过 provider 订阅）。
class SettingsStore {
  SettingsStore(this._box);

  static const String _keyThemeMode = 'themeMode';
  static const String _keyInterfaceStyle = 'interfaceStyle';
  static const String _keyReaderMode = 'readerMode';
  static const String _keyPageTurnAnimation = 'pageTurnAnimation';
  static const String _keyAutoSwitchHost = 'autoSwitchHost';
  static const String _keyRememberPassword = 'rememberPassword';
  static const String _keySaveImagePath = 'saveImagePath';
  static const String _keyAutoUpdateCheck = 'autoUpdateCheck';
  static const String _keySkippedReleaseTag = 'skippedReleaseTag';
  static const _keyJm = 'jmEnabled';
  static const _keyPixiv = 'pixivSettings';

  final Box<dynamic> _box;

  AppSettings read() => AppSettings(
        themeMode: AppThemeMode.fromCode(_box.get(_keyThemeMode) as String?),
        interfaceStyle:
            AppInterfaceStyle.fromCode(_box.get(_keyInterfaceStyle) as String?),
        defaultReaderMode: (_box.get(_keyReaderMode) as String?) ?? 'paged',
        pageTurnAnimation: (_box.get(_keyPageTurnAnimation) as bool?) ?? true,
        autoSwitchHost: (_box.get(_keyAutoSwitchHost) as bool?) ?? true,
        rememberPassword: (_box.get(_keyRememberPassword) as bool?) ?? true,
        saveImagePath: normalizeSaveDir(
          (_box.get(_keySaveImagePath) as String?) ?? defaultSaveImageDir,
        ),
        autoUpdateCheck: (_box.get(_keyAutoUpdateCheck) as bool?) ?? true,
        skippedReleaseTag: (_box.get(_keySkippedReleaseTag) as String?) ?? '',
        jmEnabled: _box.get(_keyJm) as bool? ?? true,
        pixivEnabled:
            (_pixiv['enabled'] ?? _box.get('pixivEnabled')) as bool? ?? true,
        pixivContent: switch (_pixiv['viewerContent']) {
          'r18' => PixivContentLevel.r18,
          'r18g' => PixivContentLevel.r18g,
          _ => PixivContentLevel.allAges,
        },
        pixivApiSource: switch (_pixiv['api'] ?? _box.get('pixivApiSource')) {
          'hibi' || 'domestic' => PixivApiSource.domestic,
          'official' => PixivApiSource.official,
          'pictures' => PixivApiSource.pictures,
          _ => PixivApiSource.auto,
        },
        pixivMetadataBase: _pixiv['base'] as String? ?? '',
        pixivMirrorHost: switch (_pixiv['image'] ??
            (_box.get('pixivImageSource') == 'official'
                ? 'i.pximg.net'
                : _box.get('pixivMirrorHost'))) {
          'pixiv.pictures' => 'api.pxve.cc',
          final String host => host,
          _ => '',
        },
      );

  Map get _pixiv => _box.get(_keyPixiv) as Map? ?? const {};

  Future<void> write(AppSettings settings) => _box.putAll({
        _keyThemeMode: settings.themeMode.code,
        _keyInterfaceStyle: settings.interfaceStyle.code,
        _keyReaderMode: settings.defaultReaderMode,
        _keyPageTurnAnimation: settings.pageTurnAnimation,
        _keyAutoSwitchHost: settings.autoSwitchHost,
        _keyRememberPassword: settings.rememberPassword,
        _keySaveImagePath: settings.saveImagePath,
        _keyAutoUpdateCheck: settings.autoUpdateCheck,
        _keySkippedReleaseTag: settings.skippedReleaseTag,
        _keyJm: settings.jmEnabled,
        _keyPixiv: {
          'enabled': settings.pixivEnabled,
          'viewerContent': settings.pixivContent.name,
          'api': settings.pixivApiSource.name,
          'base': settings.pixivMetadataBase,
          'image': settings.pixivMirrorHost,
        },
      });
}

final Provider<SettingsStore> settingsStoreProvider = Provider<SettingsStore>(
  (ref) => SettingsStore(Hive.box<dynamic>(HiveBoxes.settings)),
);

final NotifierProvider<SettingsNotifier, AppSettings> settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(settingsStoreProvider).read();

  Future<void> _commit(AppSettings next) async {
    state = next;
    await ref.read(settingsStoreProvider).write(next);
  }

  Future<void> setThemeMode(AppThemeMode mode) =>
      _commit(state.copyWith(themeMode: mode));

  Future<void> setJmEnabled(bool value) =>
      _commit(state.copyWith(jmEnabled: value));
  Future<void> setPixivEnabled(bool value) =>
      _commit(state.copyWith(pixivEnabled: value));
  Future<void> setPixivContent(PixivContentLevel value) =>
      _commit(state.copyWith(pixivContent: value));
  Future<void> setPixivApiSource(PixivApiSource value) =>
      _commit(state.copyWith(pixivApiSource: value));
  Future<void> setPixivMetadataBase(String value) =>
      _commit(state.copyWith(pixivMetadataBase: value.trim()));
  Future<void> setPixivMirrorHost(String value) =>
      _commit(state.copyWith(pixivMirrorHost: value));

  Future<void> setInterfaceStyle(AppInterfaceStyle style) =>
      _commit(state.copyWith(interfaceStyle: style));

  Future<void> setDefaultReaderMode(String mode) =>
      _commit(state.copyWith(defaultReaderMode: mode));

  Future<void> setPageTurnAnimation(bool enabled) =>
      _commit(state.copyWith(pageTurnAnimation: enabled));

  Future<void> setAutoSwitchHost(bool enabled) =>
      _commit(state.copyWith(autoSwitchHost: enabled));

  Future<void> setRememberPassword(bool enabled) =>
      _commit(state.copyWith(rememberPassword: enabled));

  /// 保存图片目录（自动去掉首尾斜杠，空值回落默认目录）。
  Future<void> setSaveImagePath(String path) =>
      _commit(state.copyWith(saveImagePath: normalizeSaveDir(path)));

  /// 启动自动检查更新。
  Future<void> setAutoUpdateCheck(bool enabled) =>
      _commit(state.copyWith(autoUpdateCheck: enabled));

  /// 记住「跳过此版本」的 tag（空字符串 = 不跳过任何版本）。
  Future<void> setSkippedReleaseTag(String tag) =>
      _commit(state.copyWith(skippedReleaseTag: tag.trim()));
}

/// 便捷派生：MaterialApp 的 ThemeMode。
final Provider<ThemeMode> themeModeProvider = Provider<ThemeMode>(
  (ref) => ref.watch(settingsProvider).themeMode.themeMode,
);

/// 便捷派生：当前界面材质。
final Provider<AppInterfaceStyle> interfaceStyleProvider =
    Provider<AppInterfaceStyle>(
  (ref) => ref.watch(settingsProvider).interfaceStyle,
);
