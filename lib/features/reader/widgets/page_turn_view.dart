import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../core/theme/interface_style_scope.dart';

/// 左右翻页（电子书模式）：整屏一页，页面滑入滑出。
class PageTurnView extends StatefulWidget {
  const PageTurnView({
    required this.controller,
    required this.total,
    required this.itemBuilder,
    required this.onPageChanged,
    super.key,
    this.physics,
    this.animate = true,
  });

  static bool shouldAnimate(BuildContext context, bool pageTurnAnimation) =>
      pageTurnAnimation &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
      !GlassAccessibilityData.of(context).reduceMotion;

  static Duration turnDuration(BuildContext context) =>
      Duration(milliseconds: context.isLiquidGlass ? 320 : 240);

  static Curve turnCurve(BuildContext context) => context.isLiquidGlass
      ? Curves.fastEaseInToSlowEaseOut
      : Curves.easeOutCubic;

  final PageController controller;
  final int total;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int> onPageChanged;

  /// 缩放中传 [NeverScrollableScrollPhysics]：把拖动让给图片平移。
  final ScrollPhysics? physics;
  final bool animate;

  @override
  State<PageTurnView> createState() => _PageTurnViewState();
}

class _PageTurnViewState extends State<PageTurnView> {
  double _dragDistance = 0;

  @override
  Widget build(BuildContext context) {
    final animate = PageTurnView.shouldAnimate(context, widget.animate);
    final instantSwipe = !animate && widget.physics == null;
    final glass = context.isLiquidGlass;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return GestureDetector(
      onHorizontalDragStart: instantSwipe ? (_) => _dragDistance = 0 : null,
      onHorizontalDragUpdate: instantSwipe
          ? (event) => _dragDistance += event.primaryDelta ?? 0
          : null,
      onHorizontalDragEnd: instantSwipe
          ? (event) {
              final velocity = event.primaryVelocity ?? 0;
              final delta = velocity.abs() >= 400 ? velocity : _dragDistance;
              if ((velocity.abs() < 400 && delta.abs() < 44) ||
                  widget.total < 2 ||
                  !widget.controller.hasClients) {
                return;
              }
              final current = widget.controller.page!.round();
              final target = (current - delta.sign.toInt() * direction)
                  .clamp(0, widget.total - 1);
              if (target != current) widget.controller.jumpToPage(target);
            }
          : null,
      child: PageView.builder(
        controller: widget.controller,
        itemCount: widget.total,
        onPageChanged: (index) => widget.onPageChanged(index + 1),
        allowImplicitScrolling: true,
        physics: widget.physics ??
            (instantSwipe
                ? const NeverScrollableScrollPhysics()
                : glass
                    ? const BouncingScrollPhysics(
                        decelerationRate: ScrollDecelerationRate.fast,
                      )
                    : null),
        itemBuilder: glass
            ? (context, index) => _buildGlassPage(context, index, animate)
            : widget.itemBuilder,
      ),
    );
  }

  Widget _buildGlassPage(BuildContext context, int index, bool animate) {
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      child: widget.itemBuilder(context, index),
      builder: (context, child) {
        final position = controller.positions.singleOrNull;
        final page =
            position?.hasContentDimensions == true ? controller.page : null;
        final delta = index - (page ?? controller.initialPage);
        final turning =
            animate && position != null && delta.abs() > 0 && delta.abs() < 1;
        final distance = turning ? delta.abs() : 0.0;
        final scale = 1 - .06 * distance;
        final offset = turning
            ? -delta * direction * position.viewportDimension * .035
            : 0.0;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(scale, scale, 1)
            ..setTranslationRaw(offset, 0, 0),
          child: ClipRSuperellipse(
            clipBehavior: turning ? Clip.antiAlias : Clip.none,
            borderRadius: BorderRadius.circular(
              28.0 * (distance * 4).clamp(0.0, 1.0),
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                gradient: turning
                    ? RadialGradient(
                        radius: .8,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: .16 * distance),
                        ],
                      )
                    : null,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
