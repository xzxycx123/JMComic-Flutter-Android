import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../icons/app_icons.dart';
import '../../theme/app_glass_theme.dart';
import '../../theme/interface_style_scope.dart';
import 'app_list_tile.dart';
import 'app_settings_tile.dart';
import 'app_sheet.dart';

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
  final _menu = GlassMenuController();
  LocalHistoryEntry? _history;

  void _removeHistory() {
    final entry = _history;
    _history = null;
    entry?.remove();
  }

  void _toggle(VoidCallback toggle) {
    toggle();
    final route = ModalRoute.of(context);
    if (route == null || _history != null || !_menu.isOpen) return;
    final entry = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        if (_history == null) return;
        _history = null;
        _menu.close();
      },
    );
    _history = entry;
    route.addLocalHistoryEntry(entry);
  }

  @override
  void dispose() {
    _removeHistory();
    super.dispose();
  }

  Widget _trigger(VoidCallback activate) => AppSettingsTile(
        icon: widget.icon,
        title: widget.title,
        value: widget.options[widget.value],
        trailing: const SvgIcon(AppIcons.chevronDown, size: 18),
        onTap: activate,
      );

  Widget? _check(T value) =>
      value == widget.value ? const SvgIcon(AppIcons.check, size: 18) : null;

  Future<void> _showSheet() async {
    final selected = await AppSheet.show<T>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in widget.options.entries)
            Semantics(
              selected: option.key == widget.value,
              child: AppListTile(
                title: Text(option.value),
                trailing: _check(option.key),
                onTap: () => Navigator.of(sheet).pop(option.key),
              ),
            ),
        ],
      ),
    );
    if (mounted && selected != null) widget.onSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    if (!context.isLiquidGlass) return _trigger(_showSheet);

    final theme = AppGlassTheme.of(context);
    final media = MediaQuery.of(context);
    return GlassMenu(
      controller: _menu,
      onClose: _removeHistory,
      triggerBuilder: (_, toggle) => _trigger(() => _toggle(toggle)),
      menuSemanticLabel: widget.title,
      menuAlignment: GlassMenuAlignment.topRight,
      menuWidth:
          (media.size.width - media.padding.horizontal - 32).clamp(1.0, 288.0),
      maxStackHeight: media.size.height * .65,
      autoAdjustToScreen: true,
      menuBorderRadius: 26,
      itemBorderRadius: 16,
      menuPadding: const EdgeInsets.all(10),
      quality: AppGlassTheme.overlayQuality,
      settings: theme.overlay,
      morphSpeed: theme.reduceMotion ? MorphSpeed.instant : MorphSpeed.normal,
      stretch: theme.reduceMotion ? 0 : .5,
      interactionScale: theme.reduceMotion ? 1 : 1.02,
      items: [
        for (final option in widget.options.entries)
          GlassMenuItem(
            title: option.value,
            semanticsSelected: option.key == widget.value,
            trailing: _check(option.key),
            enablePressScale: !theme.reduceMotion,
            onTap: () => widget.onSelected(option.key),
          ),
      ],
    );
  }
}
