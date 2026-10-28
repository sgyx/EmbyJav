import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 安卓上在最底层页面按返回：两秒内再按一次才退出 App，防止误触。
///
/// [onBack] 先处理一次返回（比如手机底部标签不在首页时先回首页），返回 true 表示已处理、这次不算退出。
/// 只在安卓上生效；桌面没有返回键，套上也没有影响。
class ExitGuard extends StatefulWidget {
  const ExitGuard({super.key, required this.child, this.onBack});

  final Widget child;
  final bool Function()? onBack;

  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  DateTime? _lastBack;

  static const _window = Duration(seconds: 2);

  void _handle() {
    if (widget.onBack?.call() ?? false) return;
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < _window) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('再按一次返回键退出'), duration: _window),
      );
  }

  @override
  Widget build(BuildContext context) {
    // 用 defaultTargetPlatform 而不是 dart:io 的 Platform：测试里能切成安卓
    if (defaultTargetPlatform != TargetPlatform.android) return widget.child;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handle();
      },
      child: widget.child,
    );
  }
}
