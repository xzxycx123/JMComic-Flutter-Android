import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../theme/app_glass_theme.dart';

class AppGlassPopover extends StatefulWidget {
  const AppGlassPopover({
    super.key,
    required this.triggerBuilder,
    required this.contentBuilder,
    this.height,
    this.onOpenChanged,
  });

  final Widget Function(BuildContext, VoidCallback) triggerBuilder;
  final Widget Function(BuildContext, VoidCallback) contentBuilder;
  final double? height;
  final ValueChanged<bool>? onOpenChanged;

  @override
  State<AppGlassPopover> createState() => _AppGlassPopoverState();
}

class _AppGlassPopoverState extends State<AppGlassPopover> {
  final _controller = GlassPopoverController();
  LocalHistoryEntry? _history;

  void _open() {
    final route = ModalRoute.of(context);
    if (route != null && _history == null) {
      final entry = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: () {
          if (_history == null) return;
          _history = null;
          _controller.close();
        },
      );
      _history = entry;
      route.addLocalHistoryEntry(entry);
    }
    widget.onOpenChanged?.call(true);
  }

  void _removeHistory() {
    final entry = _history;
    _history = null;
    entry?.remove();
  }

  @override
  void dispose() {
    _removeHistory();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppGlassTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final safeArea = MediaQuery.viewPaddingOf(context);
    final maxHeight = (size.height - safeArea.vertical - 24).clamp(1.0, 336.0);
    return GlassPopover(
      controller: _controller,
      triggerBuilder: widget.triggerBuilder,
      contentBuilder: (context, close) => InheritedGlassSurfaceStyle(
        surfaceStyle: GlassSurfaceStyle.solid,
        child: Builder(
          builder: (context) => widget.contentBuilder(context, close),
        ),
      ),
      popoverWidth: (size.width - safeArea.horizontal - 24).clamp(1.0, 288.0),
      popoverHeight: widget.height?.clamp(1.0, maxHeight),
      popoverBorderRadius: 20,
      settings: theme.overlay,
      quality: AppGlassTheme.overlayQuality,
      morphSpeed: theme.reduceMotion ? MorphSpeed.instant : MorphSpeed.normal,
      blurRampDuration:
          theme.reduceMotion ? Duration.zero : AppGlassTheme.popoverBlurRamp,
      blurRampCurve: AppGlassTheme.popoverBlurCurve,
      stretch: theme.reduceMotion ? 0 : AppGlassTheme.popoverStretch,
      interactionScale: AppGlassTheme.popoverInteractionScale,
      enableInteractionGlow: !theme.reduceMotion,
      onOpen: _open,
      onClose: () {
        _removeHistory();
        widget.onOpenChanged?.call(false);
      },
    );
  }
}
