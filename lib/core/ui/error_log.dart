import 'package:flutter/material.dart';

import '../icons/app_icons.dart';
import 'glass/app_button.dart';
import 'glass/app_dialog.dart';

const errorLogLabel = '查看错误日志';

Future<void> showErrorLog(BuildContext context, Object error) {
  return AppDialog.show<void>(
    context: context,
    title: '错误日志',
    contentBuilder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.45,
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          error.toString(),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ),
    actions: const [AppDialogAction<void>(label: '关闭', primary: true)],
  );
}

class ErrorLogButton extends StatelessWidget {
  const ErrorLogButton(this.error, {super.key});

  final Object error;

  @override
  Widget build(BuildContext context) => AppButton.text(
        label: errorLogLabel,
        onPressed: () => showErrorLog(context, error),
      );
}

/// 保留已有列表，加载更多失败时允许单独查看原因。
class LoadMoreError extends StatelessWidget {
  const LoadMoreError({required this.error, required this.onRetry, super.key});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        children: [
          AppButton.text(
            onPressed: onRetry,
            leadingIcon: SvgIcon(
              AppIcons.refresh,
              size: 16,
              color: Theme.of(context).colorScheme.primary,
            ),
            label: '加载失败，点此重试',
          ),
          ErrorLogButton(error),
        ],
      );
}
