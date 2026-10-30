import 'dart:io';

import 'package:flutter/material.dart';

import '../platform.dart';
import 'theme.dart';

/// 桌面版窗口的标题栏跟着界面走（用户 2026-10-30：系统标题栏的颜色和下面的界面不搭）。
///
/// - Windows：保留系统标题栏和按钮，把它的颜色改成界面底色（`AppPlatform.setTitleBarColor`，Windows 11 才支持改色，
///   Windows 10 上只跟着切深浅色）。
/// - Mac：标题栏透明、界面铺满窗口（`MainFlutterWindow.swift`），左上角红黄绿按钮还在原位，
///   这里在顶部留一条和界面同色的空条给它们，免得盖住侧栏和返回按钮；进入全屏时系统标题栏藏起来，这条也收起。
///
/// 播放页的底是黑的，打开时把标题栏也换成黑色（[windowChromeOverride]），退出播放页再恢复。
class WindowChrome extends StatelessWidget {
  const WindowChrome({super.key, required this.child});

  final Widget child;

  /// Mac 标题栏的高度（系统标准值，红黄绿按钮就在这一条里）。
  static const macTitleBarHeight = 28.0;

  static bool get _desktop => Platform.isWindows || Platform.isMacOS;

  @override
  Widget build(BuildContext context) {
    if (!_desktop) return child;
    final t = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<Color?>(
      valueListenable: windowChromeOverride,
      builder: (context, override, _) {
        final color = override ?? t.ground;
        final isDark = override != null || dark;
        _sendColor(color, isDark ? const Color(0xFFF4F0E8) : t.ink, isDark);
        if (!Platform.isMacOS) return child;
        return ValueListenableBuilder<bool>(
          valueListenable: AppPlatform.windowFullscreen,
          builder: (context, fullscreen, _) => ColoredBox(
            color: color,
            child: Column(
              children: [
                if (!fullscreen) const SizedBox(height: macTitleBarHeight),
                Expanded(child: child),
              ],
            ),
          ),
        );
      },
    );
  }

  static (Color, Color, bool)? _sent;

  /// 只在颜色变了时才发给原生那边：build 很频繁，没必要每次都调。
  static void _sendColor(Color background, Color text, bool dark) {
    final next = (background, text, dark);
    if (_sent == next) return;
    _sent = next;
    AppPlatform.setTitleBarColor(background, text, dark);
  }
}

/// 不为 null 时标题栏用这个颜色（播放页设成黑色）。
final windowChromeOverride = ValueNotifier<Color?>(null);
