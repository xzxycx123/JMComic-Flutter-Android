import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../data/local/progress_store.dart';
import '../../core/theme/app_typography.dart';
import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';
import '../../data/models/pixiv_artwork.dart';
import '../reader/reader_page.dart';
import '../reader/widgets/page_turn_view.dart';
import '../reader/widgets/reader_hud.dart';
import '../reader/widgets/reader_tap_zones.dart';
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
            skipLoadingOnRefresh: false,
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
  late final PageController _horizontal;
  late int _position;
  Timer? _hudTimer;
  int? _previewPage;
  int _zoomRevision = 0;
  int? _lockedPage;
  bool _visible = true;
  bool _saving = false;

  int get _total => widget.artwork.pages.length;
  int get _page => math.min(_position, _total);
  bool get _locked => _lockedPage != null;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPage.clamp(1, _total);
    _horizontal = PageController(initialPage: _position - 1, keepPage: false);
    _recordPage();
    unawaited(_useEdgeToEdge());
    _restartHudTimer();
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _horizontal.dispose();
    super.dispose();
  }

  Future<void> _useEdgeToEdge() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {
      // Some desktop hosts do not expose system chrome.
    }
  }

  void _toggleHud() {
    setState(() => _visible = !_visible);
    _restartHudTimer();
  }

  void _restartHudTimer() {
    _hudTimer?.cancel();
    if (!_visible) return;
    _hudTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      _toggleHud();
    });
  }

  void _recordPage() {
    final store = ref.read(progressStoreProvider);
    unawaited(
      store
          .write(
        widget.id,
        ProgressStore.pixivChapter,
        ReaderProgress(
          page: _page,
          total: _total,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
          albumTitle: widget.artwork.title,
          chapterTitle: widget.artwork.author,
        ),
      )
          .catchError((Object error) {
        debugPrint('Pixiv 阅读进度保存失败：$error');
      }),
    );
  }

  void _setPosition(int position) {
    if (_position == position) return;
    setState(() => _position = position);
    if (position <= _total) _recordPage();
    if (_previewPage == null) _restartHudTimer();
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
    if (_horizontal.hasClients) {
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
    }
  }

  void _nudge(int delta) {
    if (!_locked) _jump(_position + delta);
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
                      onPressed: widget.onExit,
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
          child: PageTurnView(
            controller: _horizontal,
            total: _total + 1,
            animate: ref.watch(
              settingsProvider.select((s) => s.pageTurnAnimation),
            ),
            physics: physics,
            itemBuilder: buildItem,
            onPageChanged: _setPosition,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_locked,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) widget.onExit();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(builder: _readerBody),
            if (!_locked && !context.isLiquidGlass)
              AppBackEdge(onBack: widget.onExit),
            ReaderHud(
              title: widget.artwork.title,
              page: _previewPage ?? _page,
              total: _total,
              visible: _visible,
              onExit: widget.onExit,
              onSavePage:
                  _position <= _total ? () => _savePage(_page - 1) : null,
              savingPage: _saving && _position <= _total,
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
  final _points = <int, Offset>{};
  final _transform = TransformationController();
  double _scale = 1;
  Offset _offset = Offset.zero;
  Offset _tapPosition = Offset.zero;

  bool get _zoomed => _scale > 1;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _reportInteraction() =>
      widget.onInteractionChanged(_zoomed || _points.length > 1);

  void _setTransform(double scale, Offset offset) {
    final size = context.size!;
    _scale = scale;
    _offset = Offset(
      offset.dx.clamp(size.width * (1 - scale), 0.0),
      offset.dy.clamp(size.height * (1 - scale), 0.0),
    );
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(_offset.dx, _offset.dy, 0);
  }

  void _doubleTap() {
    const scale = 2.2;
    if (_zoomed) {
      _setTransform(1, Offset.zero);
    } else {
      _setTransform(scale, _tapPosition * (1 - scale));
    }
    _reportInteraction();
  }

  // Track both contacts before the pager's drag recognizer can claim the
  // gesture. The image point under their midpoint stays under their midpoint.
  void _move(PointerMoveEvent event) {
    final previous = _points[event.pointer];
    if (previous == null) return;
    final current = event.localPosition;
    _points[event.pointer] = current;
    if (_points.length == 1) {
      if (_zoomed) _setTransform(_scale, _offset + current - previous);
      return;
    }
    if (_points.length != 2) return;
    final anchor = _points.keys.first == event.pointer
        ? _points.values.last
        : _points.values.first;
    final distance = (previous - anchor).distance;
    if (distance < 1) return;
    final scale =
        (_scale * (current - anchor).distance / distance).clamp(1.0, 4.0);
    final focal = (current + anchor) / 2;
    final oldFocal = (previous + anchor) / 2;
    _setTransform(scale, focal - (oldFocal - _offset) * (scale / _scale));
  }

  void _release(PointerEvent event) {
    _points.remove(event.pointer);
    if (_points.length < 2 && _scale <= 1.01) _setTransform(1, Offset.zero);
    _reportInteraction();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final loaded = ref.watch(
      pixivImageProvider(page.image).select((image) => image.hasValue),
    );
    final preview = page.thumbnail;
    final canZoom = loaded ||
        (preview != null &&
            ref.watch(
              pixivImageProvider(preview).select((image) => image.hasValue),
            ));
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (!canZoom) return;
        _points[event.pointer] = event.localPosition;
        _reportInteraction();
      },
      onPointerMove: _move,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown:
            canZoom ? (details) => _tapPosition = details.localPosition : null,
        onDoubleTap: canZoom ? _doubleTap : null,
        child: ClipRect(
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: _transform,
            builder: (_, matrix, child) => Transform(
              transform: matrix,
              child: child,
            ),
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
      ),
    );
  }
}
