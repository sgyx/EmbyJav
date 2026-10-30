import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 系统能力：认出 Quest、查播放器装没装、唤起别的应用、用浏览器打开网页。
/// 安卓端实现在 MainActivity.kt，Mac 端（只有 openWeb）在 MainFlutterWindow.swift。
class AppPlatform {
  static const _channel = MethodChannel('embyjav/platform');

  /// 在 Quest 头显里运行（Quest 跑的是安卓版）。
  /// 在 Mac 上调 Quest 布局时可以用 `--dart-define=QUEST=true` 假装是 Quest。
  static bool isQuest = const bool.fromEnvironment('QUEST');

  /// Mac 窗口是不是全屏（`MainFlutterWindow.swift` 进出全屏时通知过来）。全屏时系统标题栏藏起来，
  /// 顶部给红黄绿按钮留的条也要收起（`ui/window_chrome.dart`）。
  static final windowFullscreen = ValueNotifier<bool>(false);

  static Future<void> init() async {
    if (Platform.isMacOS) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'fullscreenChanged') {
          windowFullscreen.value = call.arguments == true;
        }
      });
      return;
    }
    if (!Platform.isAndroid) return;
    try {
      final info = await _channel.invokeMapMethod<String, String>('deviceInfo');
      final maker = (info?['manufacturer'] ?? '').toLowerCase();
      final model = (info?['model'] ?? '').toLowerCase();
      // Quest 3 是 Oculus / Quest 3 / eureka；以后的型号厂商可能改成 Meta
      isQuest =
          isQuest ||
          model.contains('quest') ||
          maker == 'oculus' ||
          maker == 'meta';
    } on PlatformException {
      // 认不出就按普通安卓处理，不影响启动
    }
  }

  static Future<bool> isInstalled(String package) async {
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('isInstalled', {
          'package': package,
        }) ??
        false;
  }

  /// 用 ACTION_VIEW 打开地址。返回 false 表示没有应用能打开。
  static Future<bool> launch(
    String url, {
    String? package,
    String? type,
    bool clearTask = false,
  }) async {
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('launch', {
          'url': url,
          'package': package,
          'type': type,
          'clearTask': clearTask,
        }) ??
        false;
  }

  /// 播放页窗口亮度（0–1）。只有安卓有；其他平台、取不到时返回 null，播放页就不提供滑动调亮度。
  static Future<double?> brightness() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<double>('brightness');
    } on PlatformException {
      return null;
    }
  }

  /// 只改本窗口亮度，不动系统设置；传 null 还给系统（离开播放页时）。
  static Future<void> setBrightness(double? value) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setBrightness', {'value': value});
    } on PlatformException {
      // 调不了就算了，不影响播放
    }
  }

  /// 用系统浏览器打开网页（想要清单里的作品详情页、JavDB 搜索）。返回 false 表示打不开。
  /// Windows 用 rundll32 交给默认浏览器：它是窗口程序，不会像 `cmd /c start` 那样闪黑窗口。
  static Future<bool> openWeb(String url) async {
    try {
      if (Platform.isAndroid) return await launch(url);
      if (Platform.isMacOS) {
        return await _channel.invokeMethod<bool>('openWeb', {'url': url}) ??
            false;
      }
      if (Platform.isWindows) {
        await Process.start('rundll32', ['url.dll,FileProtocolHandler', url]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [url]);
        return true;
      }
    } on ProcessException {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
    return false;
  }

  /// 桌面版把窗口标题栏换成界面的颜色（`ui/window_chrome.dart`）。Windows 改 DWM 标题栏颜色
  /// （`windows/runner/flutter_window.cpp`），Mac 设窗口底色和深浅外观（`MainFlutterWindow.swift`）。
  /// 颜色拆成 0–255 的整数传：完整的 ARGB 超过 32 位整数，Windows 那边要多判断一种类型。
  static Future<void> setTitleBarColor(
    Color background,
    Color text,
    bool dark,
  ) async {
    if (!Platform.isWindows && !Platform.isMacOS) return;
    int c(double v) => (v * 255).round().clamp(0, 255);
    try {
      await _channel.invokeMethod('setTitleBarColor', {
        'r': c(background.r),
        'g': c(background.g),
        'b': c(background.b),
        'tr': c(text.r),
        'tg': c(text.g),
        'tb': c(text.b),
        'dark': dark,
      });
    } on MissingPluginException {
      // 测试环境、旧版原生代码：标题栏保持系统默认，不影响使用
    } on PlatformException {
      // 同上
    }
  }
}
