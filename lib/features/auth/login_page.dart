import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons/app_icons.dart';
import '../../core/network/api_exception.dart';
import '../../core/icons/app_images.dart';

import '../../core/ui/glass/app_glass.dart';
import '../../data/local/settings_store.dart';

import '../collect/collect_providers.dart';
import '../collect/favorites_sync.dart';

/// 登录页：用户名 / 密码（ASCII-only），成功后自动做一次收藏双向同步。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  bool _busy = false;

  bool _showPassword = false;
  bool? _remember;

  static final List<TextInputFormatter> _asciiOnly = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'[\x20-\x7E]')),
  ];

  bool get _rememberPassword =>
      _remember ?? ref.read(settingsProvider).rememberPassword;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final username = _username.text.trim();
    final password = _password.text;
    FocusScope.of(context).unfocus();
    if (username.isEmpty || password.isEmpty) {
      await AppDialog.show<void>(
        context: context,
        title: '请填写登录信息',
        message: '请输入用户名和密码',
        actions: const <AppDialogAction<void>>[
          AppDialogAction(label: '知道了', primary: true),
        ],
      );
      return;
    }
    setState(() => _busy = true);

    try {
      await ref.read(accountSessionProvider.notifier).login(
            username,
            password,
            remember: _rememberPassword,
          );
    } catch (_) {
      // 从 Provider 统一读取登录结果。
    }
    if (!mounted) return;

    final async = ref.read(accountSessionProvider);
    final session = async.valueOrNull;
    if (session == null || !session.isLoggedIn) {
      setState(() => _busy = false);
      await _showFailureDialog(async.error);
      return;
    }

    unawaited(ref.read(favoritesSyncProvider.notifier).syncNow());
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/mine');
    }
  }

  Future<void> _showFailureDialog(Object? error) async {
    final message =
        error is JmContentException ? error.message : '暂时无法登录，请稍后再试';
    final retry = await AppDialog.show<bool>(
      context: context,
      title: '登录失败',
      iconBuilder: (dialogContext) => SvgIcon(
        AppIcons.alert,
        color: Theme.of(dialogContext).colorScheme.error,
        size: 28,
      ),
      message: message,
      actions: const <AppDialogAction<bool>>[
        AppDialogAction(label: '知道了'),
        AppDialogAction(label: '重试', result: true, primary: true),
      ],
    );
    if (retry == true && mounted) unawaited(_submit());
  }

  Future<void> _setRememberPassword(bool value) async {
    setState(() => _remember = value);
    final auth = value ? null : ref.read(authRepositoryProvider);
    await ref.read(settingsProvider.notifier).setRememberPassword(value);
    await auth?.forgetPassword();
  }

  Widget _rememberTile() {
    final value = _rememberPassword;
    const label = '记住密码';
    final onChanged = _busy ? null : _setRememberPassword;
    return AppSettingsTile(
      title: label,
      onTap: onChanged == null ? null : () => onChanged(!value),
      trailing: AppSwitch.adaptive(
        value: value,
        onChanged: onChanged,
        semanticLabel: label,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppGlassPage(
      appBar: AppGlassAppBar(
        leading: AppIconButton(
          tooltip: '返回',
          icon: IconTheme(
            data: IconThemeData(color: scheme.onSurface),
            child: const SvgIcon(AppIcons.back, size: 22),
          ),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/mine'),
        ),
        title: const Text('登录'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
            children: <Widget>[
              const Center(child: BrandMark.jm(size: 64, radius: 16)),
              const SizedBox(height: 28),
              AppTextField(
                controller: _username,
                autofocus: true,
                enabled: !_busy,
                textInputAction: TextInputAction.next,
                inputFormatters: _asciiOnly,
                autofillHints: const <String>[AutofillHints.username],
                decoration: const InputDecoration(labelText: '用户名'),
                onSubmitted: (_) => _passwordFocus.requestFocus(),
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
              ),
              const SizedBox(height: 14),
              AppTextField(
                controller: _password,
                focusNode: _passwordFocus,
                enabled: !_busy,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.done,
                inputFormatters: _asciiOnly,
                autofillHints: const <String>[AutofillHints.password],
                decoration: InputDecoration(
                  labelText: '密码',
                  suffixIcon: AppIconButton(
                    glassTransparent: true,
                    tooltip: _showPassword ? '隐藏密码' : '显示密码',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _showPassword = !_showPassword),
                    icon: SvgIcon(
                      _showPassword ? AppIcons.eyeOff : AppIcons.eye,
                      size: 19,
                    ),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 8),
              _rememberTile(),
              const SizedBox(height: 14),
              AppButton(
                onPressed: _busy ? null : _submit,
                loading: context.isLiquidGlass && _busy,
                label: _busy ? '登录中…' : '登录',
                child: _busy && !context.isLiquidGlass
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          SizedBox(
                            width: 18,
                            height: 18,
                            child:
                                AppProgressIndicator.circular(strokeWidth: 2.2),
                          ),
                          SizedBox(width: 10),
                          Text('登录中…'),
                        ],
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
