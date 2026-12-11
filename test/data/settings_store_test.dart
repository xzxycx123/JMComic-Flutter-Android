import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:jm_comic/data/local/hive_init.dart';
import 'package:jm_comic/data/local/settings_store.dart';
import 'package:jm_comic/data/models/pixiv_artwork.dart';

import '../helpers/test_env.dart';

void main() {
  setUpAll(() async {
    await initTestStores();
  });

  setUp(() async {
    await clearTestBoxes();
  });

  test('界面材质默认 Metal，未知持久化值也回退 Metal', () async {
    final box = Hive.box<dynamic>(HiveBoxes.settings);
    final store = SettingsStore(box);

    expect(store.read().interfaceStyle, AppInterfaceStyle.metal);

    await box.put('interfaceStyle', 'unknown-style');
    expect(store.read().interfaceStyle, AppInterfaceStyle.metal);
  });

  test('LiquidGlass 选择即时生效并持久化，且不影响明暗模式', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container
        .read(settingsProvider.notifier)
        .setInterfaceStyle(AppInterfaceStyle.liquidGlass);

    expect(
      container.read(interfaceStyleProvider),
      AppInterfaceStyle.liquidGlass,
    );
    expect(container.read(settingsProvider).themeMode, AppThemeMode.light);

    final restored = SettingsStore(
      Hive.box<dynamic>(HiveBoxes.settings),
    ).read();
    expect(restored.interfaceStyle, AppInterfaceStyle.liquidGlass);
    expect(restored.themeMode, AppThemeMode.light);
  });

  test('保存图片目录默认 Pictures/JMComicDownloader，可改且自动归一化', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(settingsProvider).saveImagePath,
      'Pictures/JMComicDownloader',
    );

    await container
        .read(settingsProvider.notifier)
        .setSaveImagePath('/Download/JMComic/');
    expect(container.read(settingsProvider).saveImagePath, 'Download/JMComic');

    final restored =
        SettingsStore(Hive.box<dynamic>(HiveBoxes.settings)).read();
    expect(restored.saveImagePath, 'Download/JMComic');

    // 清空回落默认目录。
    await container.read(settingsProvider.notifier).setSaveImagePath('   ');
    expect(
      restoredDefault(),
      'Pictures/JMComicDownloader',
      reason: '空白目录必须回落到默认 Pictures/JMComicDownloader',
    );
  });

  test('旧 Pixiv 开关和镜像可迁移，新线路设置和开关可独立恢复', () async {
    final box = Hive.box<dynamic>(HiveBoxes.settings);
    await box.putAll({
      'pixivEnabled': false,
      'pixivApiSource': 'hibi',
      'pixivMirrorHost': 'pixiv.pictures',
    });
    final store = SettingsStore(box);
    expect(store.read().pixivEnabled, isFalse);
    expect(store.read().pixivContent, PixivContentLevel.allAges);
    expect(store.read().pixivApiSource, PixivApiSource.domestic);
    expect(store.read().pixivMirrorHost, 'api.pxve.cc');
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(settingsProvider.notifier);
    await notifier.setPixivApiSource(PixivApiSource.pictures);
    await notifier.setPixivMetadataBase(' https://example.test/api/pixiv ');
    await notifier.setPixivMirrorHost('i.pximg.net');
    await notifier.setPixivEnabled(true);
    await notifier.setPixivContent(PixivContentLevel.r18g);
    final saved = store.read();
    expect(saved.pixivEnabled, isTrue);
    expect(saved.pixivContent, PixivContentLevel.r18g);
    expect(saved.pixivApiSource, PixivApiSource.pictures);
    expect(saved.pixivMetadataBase, 'https://example.test/api/pixiv');
    expect(saved.pixivMirrorHost, 'i.pximg.net');
  });
}

String restoredDefault() =>
    SettingsStore(Hive.box<dynamic>(HiveBoxes.settings)).read().saveImagePath;
