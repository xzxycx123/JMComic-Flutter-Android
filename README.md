# Comic Viewer · JMComic for Android

把 JM 漫画和 Pixiv 插画放在一个 Android 应用里。在线找作品，看到一半退出，下次从阅读历史接着看。想在没网的地方看漫画，也可以提前下载成 PDF。

**当前源码：1.0.0** · Android 10 及以上 · [下载 APK](https://github.com/xzxycx123/JMComic-Flutter-Android/releases/latest) · [反馈问题](https://github.com/xzxycx123/JMComic-Flutter-Android/issues)

## 安装和更新

1. 打开 [Releases](https://github.com/xzxycx123/JMComic-Flutter-Android/releases)，在对应版本的 **Assets** 里下载 `.apk`，不用下载 Source code。
2. 在手机上打开 APK，按系统提示允许本次安装。安装后在桌面找 **Comic Viewer**。
3. 以后可以在「我的 → 全部设置 → 检查新版本」更新。建议沿用同一来源的安装包，避免签名不同导致无法覆盖安装。

## 实机预览

| JM 首页 | 我的 | 全部设置 |
| :---: | :---: | :---: |
| ![JM 首页和搜索入口](docs/screenshots/home.png) | ![收藏、下载与阅读历史](docs/screenshots/mine.png) | ![外观、阅读与存储设置](docs/screenshots/settings.png) |

| Pixiv 发现 | Pixiv 作品阅读器 |
| :---: | :---: |
| ![Pixiv 发现页面](docs/screenshots/pixiv.png) | ![Pixiv 作品阅读器](docs/screenshots/reader.png) |

截图来自运行 Android 12 的手机，应用版本为 1.0.0。作品画面和个人信息已做高斯模糊处理。

## 怎么用

- **找漫画**：在「JM Comic」首页点右上角的放大镜。输入关键词可以搜索；知道作品编号（车号）的话，直接输入数字就能打开详情。
- **接着看**：进入详情后选择章节。下次可以点「继续阅读」，也可以去「我的 → 阅读历史」找回作品。想换成上下滚动或左右翻页，打开「我的 → JM 设置 → 默认阅读模式」。
- **离线阅读**：在详情页点「下载」，或到「我的 → 下载」一次输入多个编号。完成后在「已完成」里打开 PDF。用文件管理器查找时，先看 `Documents/JMComics/`；如果系统不允许写入，文件会保存在应用目录里。
- **同步收藏**：在「我的 → JM 设置」登录 JM 账号，点「同步收藏」。平时从「我的 → 我的收藏」进入收藏夹。
- **看插画**：切到「Pixiv」浏览榜单，也可以搜索关键词、输入作品 ID 或粘贴作品链接。打开作品后左右翻页，双指放大，双击还原。保存原图的目录可以在「我的 → 全部设置 → 保存图片目录」里修改。

如果能看到漫画标题却加载不出图片，先到「我的 → JM 设置 → 网络线路」查看图床；如果连列表也打不开，再检查 API 线路。

## 从源码构建

准备好 Git、Flutter（自带 Dart）、64 位 JDK 17 和 Android SDK。用 Android Studio 的 SDK Manager 安装 **Android SDK Platform 36**、Build-Tools 和 Platform-Tools。

```bash
git clone https://github.com/xzxycx123/JMComic-Flutter-Android.git
cd JMComic-Flutter-Android
flutter doctor -v
flutter doctor --android-licenses
flutter pub get
flutter build apk --release
```

如果 `flutter doctor -v` 提示 Android 工具链缺少组件，先按提示补齐。构建成功后，把 `build/app/outputs/flutter-apk/app-release.apk` 传到手机安装即可。

想直接在真机上试改动？打开手机的 USB 调试，连接电脑并确认授权，然后运行：

```bash
flutter devices
flutter run --release
```

当前项目默认用本机的调试密钥给 release 包签名，适合自己测试。要分发给其他人，请先配置自己的发布签名，并保留密钥供后续更新使用。

## 参与贡献

- **反馈问题**：在 [Issues](https://github.com/xzxycx123/JMComic-Flutter-Android/issues) 写明手机型号、Android 版本、应用版本，以及按什么顺序操作会出现问题。截图请遮住账号和敏感内容。
- **改进文档或翻译**：发现步骤过时、按钮名称不对，直接提交修改即可。
- **提交代码**：Fork 仓库，新建分支，每次尽量只改一个问题。提交 PR 前运行 `flutter analyze` 和 `flutter test`，在说明里写清改了什么、怎么验证的。界面变化请附打码后的对比图。

感谢 [JMComic-Crawler-Python](https://github.com/hect0x7/JMComic-Crawler-Python) 和 [jm-mobile](https://github.com/Dedicatus546/jm-mobile) 提供参考，以及 [Liquid Glass Widgets](https://github.com/sdegenaar/liquid_glass_widgets) 提供玻璃效果组件。

## 许可与说明

本项目采用 [GPL-3.0](LICENSE)，是非官方第三方客户端，与 JM、Pixiv 无隶属关系。作品版权归各自权利人所有，请遵守来源站点的规则，只下载有权保存的内容。
