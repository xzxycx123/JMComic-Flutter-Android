import 'package:flutter/material.dart';
import '../../icons/app_icons.dart';
import '../../theme/app_typography.dart';
import 'app_settings_tile.dart';

class AppPopover<T> extends StatefulWidget {
  const AppPopover({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  final String icon;
  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  @override
  State<AppPopover<T>> createState() => _AppPopoverState<T>();
}

class _AppPopoverState<T> extends State<AppPopover<T>> {
  LocalHistoryEntry? _back;
  bool _open = false;

  void _toggle() {
    if (_open) {
      _back?.remove();
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null) return;
    _back = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        _back = null;
        if (mounted && _open) setState(() => _open = false);
      },
    );
    route.addLocalHistoryEntry(_back!);
    setState(() => _open = true);
  }

  @override
  void dispose() {
    _open = false;
    _back?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSettingsTile(
          icon: widget.icon,
          title: widget.title,
          value: widget.options[widget.value],
          trailing: AnimatedRotation(
            turns: _open ? 0.5 : 0,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: const SvgIcon(AppIcons.chevronDown, size: 16),
          ),
          onTap: _toggle,
        ),
        InlineOptions(
          expanded: _open,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .54,
            ),
            child: SingleChildScrollView(
              primary: false,
              child: Material(
                color: scheme.surfaceContainerHigh,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in widget.options.entries)
                      Semantics(
                        selected: option.key == widget.value,
                        button: true,
                        child: InkWell(
                          onTap: () {
                            _toggle();
                            widget.onSelected(option.key);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      option.value,
                                      style: AppTypography.caption.copyWith(
                                        color: option.key == widget.value
                                            ? scheme.primary
                                            : scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  if (option.key == widget.value)
                                    SvgIcon(
                                      AppIcons.check,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 收起后移除选项，展开时只占用列表内的空间。
class InlineOptions extends StatelessWidget {
  const InlineOptions({required this.expanded, required this.child, super.key});
  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return expanded ? child : const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: expanded ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 230),
      curve: Curves.easeOutCubic,
      builder: (context, value, content) {
        if (value == 0) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: value,
            child: IgnorePointer(
              ignoring: !expanded,
              child: Opacity(opacity: value, child: content),
            ),
          ),
        );
      },
      child: child,
    );
  }
}
