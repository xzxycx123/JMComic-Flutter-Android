import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import '../reader/reader_mode.dart';
import '../reader/reader_page.dart';
import '../reader/widgets/page_turn_view.dart';
import '../reader/widgets/reader_hud.dart';
import '../reader/widgets/reader_tap_zones.dart';
import '../reader/widgets/scroll_reader_view.dart';
import 'pixiv_image.dart';
import 'pixiv_providers.dart';
import 'pixiv_save.dart';

class PixivReaderPage extends ConsumerWidget {
  const PixivReaderPage({super.key, required this.id, this.initialPage = 1});

  final String id;
  final int initialPage;

  static String location(String id, {int page = 1}) =>
      '/pixiv/artwork/$id/read${page == 1 ? '' : '?page=$page'}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pixivArtworkProvider(id);
    void exit() =>
        context.canPop() ? context.pop() : context.go('/pixiv/artwork/$id');
    return ReaderPageFrame(
      child: ref.watch(provider).when(
            data: (artwork) => _PixivReader(
              key: ValueKey((id, initialPage)),
              id: id,
              artwork: artwork,
              initialPage: initialPage,
              onExit: exit,
            ),
            loading: ReaderPageLoading.new,
            error: (error, _) {
              final failure =
                  error is PixivFailure ? error : PixivFailure.invalidResponse;
              return ReaderPageError(
                message: failure.message,
                onExit: exit,
                onRetry: failure == PixivFailure.unavailable ||
                        failure == PixivFailure.unsupported
                    ? null
                    : () => ref.invalidate(provider),
              );
            },
          ),
    );
  }
}

class _PixivReader extends ConsumerStatefulWidget {
  const _PixivReader({
    required super.key,
    required this.id,
    required this.artwork,
    required this.initialPage,
    required this.onExit,
  });

  final String id;
  final PixivArtwork artwork;
  final int initialPage;
  final VoidCallback onExit;

  @override
  ConsumerState<_PixivReader> createState() => _PixivReaderState();
}

class _PixivReaderState extends ConsumerState<_PixivReader> {
  final _more = GlassMenuController();
  final _scroll = ScrollController(keepScrollOffset: false);
  late PageController _horizontal;
  List<double> _offsets = const [];
  double _imageWidth = 0;
  late int _position;
  ReaderMode _mode = ReaderMode.vertical;
  Timer? _hudTimer;
  int? _previewPage;
  int _zoomRevision = 0;
  int? _lockedPage;
  bool _visible = true;
  bool _saving = false;
  bool _moreOpen = false;

  int get _total => widget.artwork.pages.length;
  int get _page => math.min(_position, _total);
  bool get _locked => _lockedPage != null;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPage.clamp(1, _total);
    _horizontal = PageController(initialPage: _position - 1, keepPage: false);
    unawaited(_systemUi(immersive: false));
    _restartHudTimer();
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _scroll.dispose();
    _horizontal.dispose();
    unawaited(_systemUi(immersive: false));
    super.dispose();
  }

  Future<void> _systemUi({required bool immersive}) async {
    try {
      await SystemChrome.setEnabledSystemUIMode(
        immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    } catch (_) {
      // Some desktop hosts do not expose system chrome.
    }
  }

  void _toggleHud() {
    setState(() => _visible = !_visible);
    unawaited(_systemUi(immersive: !_visible));
    _restartHudTimer();
  }

  void _restartHudTimer() {
    _hudTimer?.cancel();
    if (!_visible) return;
    _hudTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_more.isOpen) {
        _restartHudTimer();
        return;
      }
      _toggleHud();
    });
  }

  void _setPosition(int position) {
    if (_position == position) return;
    setState(() => _position = position);
    if (_previewPage == null) _restartHudTimer();
  }

  int _positionAt(double offset) {
    var low = 0;
    var high = _offsets.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (_offsets[mid] <= offset + .5) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low + 1;
  }

  void _updateOffsets(double width) {
    if (_imageWidth == width) return;
    _imageWidth = width;
    var offset = 0.0;
    _offsets = [
      0,
      for (final page in widget.artwork.pages)
        offset += width * page.height / page.width,
    ];
    _restoreScrollPosition();
  }

  void _restoreScrollPosition() {
    final position = _position;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mode == ReaderMode.vertical && _scroll.hasClients) {
        _scroll.jumpTo(_offsets[position - 1]);
      }
    });
  }

  void _toggleMode() {
    setState(() {
      _mode = _mode.toggled;
      _lockedPage = null;
      _previewPage = null;
      if (_mode == ReaderMode.paged) {
        _horizontal.dispose();
        _horizontal =
            PageController(initialPage: _position - 1, keepPage: false);
      } else {
        _restoreScrollPosition();
      }
    });
    _restartHudTimer();
  }

  void _jump(int position, {bool instant = false}) {
    final target = position.clamp(1, _total + 1);
    if (_previewPage != null || _locked) {
      setState(() {
        _previewPage = null;
        if (_locked) _zoomRevision++;
        _lockedPage = null;
      });
    }
    _restartHudTimer();
    final animate = !instant &&
        PageTurnView.shouldAnimate(
          context,
          ref.read(settingsProvider).pageTurnAnimation,
        );
    if (_mode == ReaderMode.paged && _horizontal.hasClients) {
      if (animate) {
        unawaited(
          _horizontal.animateToPage(
            target - 1,
            duration: PageTurnView.turnDuration(context),
            curve: PageTurnView.turnCurve(context),
          ),
        );
      } else {
        _horizontal.jumpToPage(target - 1);
      }
    } else if (_mode == ReaderMode.vertical && _scroll.hasClients) {
      final offset = _offsets[target - 1];
      if (animate) {
        unawaited(
          _scroll.animateTo(
            offset,
            duration: PageTurnView.turnDuration(context),
            curve: PageTurnView.turnCurve(context),
          ),
        );
      } else {
        _scroll.jumpTo(offset);
      }
    }
  }

  void _nudge(int delta) {
    if (_locked) return;
    if (_mode == ReaderMode.paged) {
      _jump(_position + delta);
      return;
    }
    if (!_scroll.hasClients) return;
    final current = _scroll.position;
    final target = (current.pixels + delta * current.viewportDimension * .85)
        .clamp(0.0, _offsets.last);
    _restartHudTimer();
    if (AppGlassTheme.of(context, reader: true).reduceMotion) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _setLocked(int index, bool locked) {
    if (locked && _lockedPage == null) {
      setState(() => _lockedPage = index);
    } else if (!locked && _lockedPage == index) {
      setState(() => _lockedPage = null);
    }
  }

  Future<void> _savePage(int index) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await savePixivOriginal(
        context,
        ref,
        widget.id,
        index: index,
        page: widget.artwork.pages[index],
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _modeLabel => _mode == ReaderMode.vertical ? '连续滚动' : '左右翻页';

  void _toggleAnimation(bool next) =>
      unawaited(ref.read(settingsProvider.notifier).setPageTurnAnimation(next));

  Future<void> _openMore() async {
    _hudTimer?.cancel();
    final action = await AppSheet.show<VoidCallback>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Consumer(
          builder: (context, ref, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppListTile(
                title: const Text('翻页方式'),
                leading: SvgIcon(_mode.icon, size: 18),
                trailing: Text(_modeLabel),
                onTap: () => Navigator.of(sheet).pop(_toggleMode),
              ),
              AppListTile(
                title: const Text('翻页动画'),
                leading: const SvgIcon(AppIcons.pageMode, size: 18),
                trailing: AppSwitch.adaptive(
                  value: ref.watch(
                    settingsProvider.select((s) => s.pageTurnAnimation),
                  ),
                  semanticLabel: '翻页动画',
                  onChanged: _toggleAnimation,
                ),
              ),
              AppListTile(
                title: const Text('保存当页原图'),
                leading: const SvgIcon(AppIcons.download, size: 18),
                onTap: () =>
                    Navigator.of(sheet).pop(() => _savePage(_page - 1)),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    _restartHudTimer();
    action?.call();
  }

  Widget _glassMore(BuildContext context) {
    const ink = AppColors.readerInk;
    final theme = AppGlassTheme.of(context, reader: true);
    final style = AppTypography.body.copyWith(color: ink);
    Widget icon(String asset) => SvgIcon(asset, size: 18, color: ink);

    return Listener(
      onPointerDown: (_) {
        if (!_moreOpen) setState(() => _moreOpen = true);
        _restartHudTimer();
      },
      onPointerUp: (_) => _checkMenuOpen(),
      onPointerCancel: (_) => _checkMenuOpen(),
      child: GlassPullDownButton(
        icon: const SvgIcon(AppIcons.more, size: 16, color: ink),
        semanticLabel: '更多',
        menuSemanticLabel: '更多操作',
        buttonWidth: 34,
        buttonHeight: 34,
        menuWidth: (MediaQuery.sizeOf(context).width - 24).clamp(1, 280),
        menuBorderRadius: 26,
        menuPadding: const EdgeInsets.all(10),
        quality: AppGlassTheme.overlayQuality,
        settings: theme.overlay,
        morphSpeed: theme.reduceMotion ? MorphSpeed.instant : MorphSpeed.normal,
        controller: _more,
        onClose: () {
          if (mounted && _moreOpen) setState(() => _moreOpen = false);
          _restartHudTimer();
        },
        items: [
          GlassMenuItem(
            title: '翻页方式',
            titleStyle: style,
            icon: icon(_mode.icon),
            trailing: Flexible(
              child: Text(
                _modeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(color: ink),
              ),
            ),
            enablePressScale: !theme.reduceMotion,
            onTap: _toggleMode,
          ),
          ReaderPageTurnGlassRow(
            icon: icon(AppIcons.pageMode),
            titleStyle: style,
            onTap: () =>
                _toggleAnimation(!ref.read(settingsProvider).pageTurnAnimation),
          ),
          GlassMenuItem(
            title: '保存当页原图',
            titleStyle: style,
            icon: icon(AppIcons.download),
            enabled: !_saving,
            enablePressScale: !theme.reduceMotion,
            onTap: () => unawaited(_savePage(_page - 1)),
          ),
        ],
      ),
    );
  }

  void _checkMenuOpen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _moreOpen && !_more.isOpen) {
        setState(() => _moreOpen = false);
      }
    });
  }

  void _back() {
    if (_moreOpen && _more.isOpen) {
      _more.close();
      return;
    }
    widget.onExit();
  }

  Widget _endPage() => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '阅读完毕',
                  style:
                      AppTypography.title.copyWith(color: AppColors.readerInk),
                ),
                const SizedBox(height: 8),
                Text(
                  '共 $_total 页',
                  style: AppTypography.caption
                      .copyWith(color: AppColors.readerInk),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    AppButton(
                      onPressed: _saving ? null : () => _savePage(_total - 1),
                      cornerRadius: AppColors.radiusPill,
                      child: const Text('保存原图'),
                    ),
                    AppButton.secondary(
                      onPressed: _back,
                      cornerRadius: AppColors.radiusPill,
                      child: const Text('返回详情'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  Widget _readerBody(BuildContext context, BoxConstraints constraints) {
    final width = math.min(900.0, constraints.maxWidth);
    final viewport = constraints.maxHeight;
    _updateOffsets(width);
    final physics = _locked ? const NeverScrollableScrollPhysics() : null;
    Widget buildItem(BuildContext context, int index) {
      if (index == _total) return _endPage();
      return _ZoomableArtwork(
        key: ValueKey((index, _zoomRevision)),
        page: widget.artwork.pages[index],
        index: index,
        onInteractionChanged: (locked) => _setLocked(index, locked),
      );
    }

    return Center(
      child: SizedBox(
        width: width,
        child: ReaderTapZones(
          enabled: !_locked,
          respectChildTaps: true,
          onPrevious: () => _nudge(-1),
          onNext: () => _nudge(1),
          onToggleHud: _toggleHud,
          child: _mode == ReaderMode.paged
              ? PageTurnView(
                  controller: _horizontal,
                  total: _total + 1,
                  animate: ref.watch(
                    settingsProvider.select((s) => s.pageTurnAnimation),
                  ),
                  physics: physics,
                  itemBuilder: buildItem,
                  onPageChanged: _setPosition,
                )
              : ScrollReaderView(
                  controller: _scroll,
                  total: _total,
                  itemCount: _total + 1,
                  padding: EdgeInsets.zero,
                  physics: physics,
                  itemExtentBuilder: (index, _) => index == _total
                      ? viewport
                      : _offsets[index + 1] - _offsets[index],
                  pageAtOffset: _positionAt,
                  itemBuilder: buildItem,
                  onPageChanged: _setPosition,
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_locked && !_moreOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(builder: _readerBody),
            if (!_locked && !context.isLiquidGlass) AppBackEdge(onBack: _back),
            ReaderHud(
              title: widget.artwork.title,
              page: _previewPage ?? _page,
              total: _total,
              mode: _mode,
              visible: _visible,
              onExit: _back,
              onToggleMode: _toggleMode,
              onMore: context.isLiquidGlass ? null : _openMore,
              glassMoreBuilder: context.isLiquidGlass ? _glassMore : null,
              onSliderChanged: (preview) {
                _hudTimer?.cancel();
                setState(() => _previewPage = preview.round());
              },
              onSliderCancel: () {
                setState(() => _previewPage = null);
                _restartHudTimer();
              },
              onJump: (page) => _jump(page, instant: true),
            ),
          ],
        ),
      );
}

class _ZoomableArtwork extends ConsumerStatefulWidget {
  const _ZoomableArtwork({
    required super.key,
    required this.page,
    required this.index,
    required this.onInteractionChanged,
  });

  final PixivArtworkPage page;
  final int index;
  final ValueChanged<bool> onInteractionChanged;

  @override
  ConsumerState<_ZoomableArtwork> createState() => _ZoomableArtworkState();
}

class _ZoomableArtworkState extends ConsumerState<_ZoomableArtwork> {
  final _transform = TransformationController();
  bool _zoomed = false;
  int _pointers = 0;
  Offset _tapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed == zoomed) return;
    setState(() => _zoomed = zoomed);
    _reportInteraction();
  }

  void _reportInteraction() {
    widget.onInteractionChanged(_zoomed || _pointers > 1);
  }

  void _doubleTap() {
    final transform = Matrix4.identity();
    if (!_zoomed) {
      const scale = 2.2;
      transform
        ..setEntry(0, 0, scale)
        ..setEntry(1, 1, scale)
        ..setEntry(0, 3, _tapPosition.dx * (1 - scale))
        ..setEntry(1, 3, _tapPosition.dy * (1 - scale));
    }
    _transform.value = transform;
  }

  void _releasePointer() {
    _pointers = math.max(0, _pointers - 1);
    _reportInteraction();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final canZoom = ref.watch(
      pixivImageProvider(page.image).select((image) => image.hasValue),
    );
    return Listener(
      onPointerDown: (_) {
        _pointers++;
        _reportInteraction();
      },
      onPointerUp: (_) => _releasePointer(),
      onPointerCancel: (_) => _releasePointer(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown:
            canZoom ? (details) => _tapPosition = details.localPosition : null,
        onDoubleTap: canZoom ? _doubleTap : null,
        child: InteractiveViewer(
          transformationController: _transform,
          panEnabled: _zoomed,
          scaleEnabled: canZoom,
          maxScale: 4,
          onInteractionEnd: (_) {
            if (!_zoomed) _transform.value = Matrix4.identity();
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = math.min(
                constraints.maxWidth,
                constraints.maxHeight * page.width / page.height,
              );
              final pixels =
                  (width * MediaQuery.devicePixelRatioOf(context) * 2)
                      .ceil()
                      .clamp(1, 2400);
              return SizedBox.expand(
                child: PixivImage(
                  uri: page.image,
                  thumbnail: page.thumbnail,
                  fit: BoxFit.contain,
                  semanticLabel: '第 ${widget.index + 1} 张图片',
                  cacheWidth: math.min(page.width, pixels),
                  color: AppColors.readerInk,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
