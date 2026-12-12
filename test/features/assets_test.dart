import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/core/icons/app_icons.dart';
import 'package:jm_comic/core/icons/app_images.dart';

/// 素材守卫：pubspec 声明的位图 / SVG 必须真的能 load 出来，避免运行时才发现丢文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const images = <String>[
    AppImages.appIcon,
    AppImages.brandLogo,
    AppImages.loadingCat,
    AppImages.loadingCatLarge,
    AppImages.loadingCatFrame,
    AppImages.rocket,
    AppImages.badgeNew,
    AppImages.badgeHot,
    AppImages.badgeDay,
    AppImages.badgeWeek,
  ];

  const icons = <String>[
    AppIcons.home,
    AppIcons.user,
    AppIcons.download,
    AppIcons.search,
    AppIcons.back,
    AppIcons.forward,
    AppIcons.chevronDown,
    AppIcons.pixiv,
    AppIcons.close,
    AppIcons.theme,
    AppIcons.bookmark,
    AppIcons.play,
    AppIcons.bookOpen,
    AppIcons.grid,
    AppIcons.list,
    AppIcons.refresh,
    AppIcons.pause,
    AppIcons.trash,
    AppIcons.folder,
    AppIcons.share,
    AppIcons.settings,
    AppIcons.check,
    AppIcons.alert,
    AppIcons.scrollMode,
    AppIcons.pageMode,
    AppIcons.more,
    AppIcons.star,
    AppIcons.starFilled,
    AppIcons.heart,
    AppIcons.heartFilled,
    AppIcons.comment,
    AppIcons.send,
  ];

  test('位图素材全部可加载', () async {
    for (final asset in images) {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
  });

  test('SVG 图标全部可加载', () async {
    for (final asset in icons) {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
  });
}
