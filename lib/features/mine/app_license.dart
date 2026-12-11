import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/ui/glass/app_glass.dart';

void showAppLicense(BuildContext context) {
  final license = rootBundle.loadString(AppConfig.licenseAsset);
  AppDialog.show<void>(
    context: context,
    title: 'GNU GPL v3.0',
    contentBuilder: (context) => SizedBox(
      width: double.maxFinite,
      height: MediaQuery.sizeOf(context).height * .45,
      child: FutureBuilder<String>(
        future: license,
        builder: (context, snapshot) => SingleChildScrollView(
          child: Text(
            '${AppConfig.licenseSummary}\n\n${snapshot.data ?? (snapshot.hasError ? '许可全文加载失败' : '加载中…')}',
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
      ),
    ),
    actions: const [AppDialogAction<void>(label: '知道了')],
  );
}
