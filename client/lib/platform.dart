import 'dart:io';

import 'package:flutter/services.dart';

/// 系统能力：认出 Quest、查播放器装没装、唤起别的应用、用浏览器打开网页。
/// 安卓端实现在 MainActivity.kt，Mac 端（只有 openWeb）在 MainFlutterWindow.swift。
class AppPlatform {
  static const _channel = MethodChannel('embyjav/platform');

  /// 在 Quest 头显里运行（Quest 跑的是安卓版）。
  /// 在 Mac 上调 Quest 布局时可以用 `--dart-define=QUEST=true` 假装是 Quest。
  static bool isQuest = const bool.fromEnvironment('QUEST');

  static Future<void> init() async {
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
}
