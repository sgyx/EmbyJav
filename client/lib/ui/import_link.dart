import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../backend/import_settings.dart';
import '../backend/import_tool.dart';
import '../session_store.dart';

/// 导入工具的可用状态。只在 Windows 上提供（刮削要用那里的代理，移动文件要用 Z: 盘）；
/// 其他设备只管浏览和播放。不轮询：打开软件时、导入完、撤回后、改了设置各查一次，侧栏红点靠它。
class ImportLink {
  ImportLink(this.store);

  final SessionStore store;
  final tool = ValueNotifier<ImportTool?>(null);
  final status = ValueNotifier<ImportStatus?>(null);
  final settings = ValueNotifier<ImportSettings>(ImportSettings());

  /// 不可用的原因（还没设置文件夹、文件夹打不开…），给导入页显示。
  final problem = ValueNotifier<String?>(null);

  /// 在 Mac 上调试导入页时可以用 `--dart-define=IMPORT=true` 打开。
  static bool get supported =>
      Platform.isWindows || const bool.fromEnvironment('IMPORT');

  String? _settingsPath;
  String? _workDir;

  Future<void> init() async {
    // 代理也给补演员头像用，那个功能每个平台都有，所以设置总是读出来
    settings.value = ImportSettings.decode(await store.importSettings());
    if (!supported) return;
    final dir = await getApplicationSupportDirectory();
    _settingsPath = '${dir.path}${Platform.pathSeparator}import_settings.json';
    _workDir = '${dir.path}${Platform.pathSeparator}import_work';
    try {
      tool.value = await ImportTool.locate(settingsPath: _settingsPath!);
      if (tool.value == null) {
        problem.value = '没找到导入工具，请重新安装 EmbyJav';
        return;
      }
      await refresh();
    } on ImportToolException catch (e) {
      problem.value = e.message;
    }
  }

  /// 把当前设置写给导入工具。每次运行前都写，设置页改了马上生效。
  Future<void> _writeSettings() async {
    final path = _settingsPath;
    if (path == null) return;
    await File(path)
        .writeAsString(ImportSettings.encodeWithWork(settings.value, _workDir));
  }

  Future<void> refresh() async {
    final t = tool.value;
    if (t == null) return;
    if (!settings.value.ready) {
      status.value = null;
      problem.value = '先在设置里选好下载文件夹和片库文件夹';
      return;
    }
    try {
      await _writeSettings();
      status.value = await t.status();
      problem.value = null;
    } catch (e) {
      status.value = null;
      problem.value = '$e';
    }
  }

  /// 每个操作前确保设置文件是最新的。
  Future<ImportTool> ready() async {
    final t = tool.value;
    if (t == null) throw ImportToolException(problem.value ?? '导入工具不可用');
    if (!settings.value.ready) {
      throw ImportToolException('先在设置里选好下载文件夹和片库文件夹');
    }
    await _writeSettings();
    return t;
  }

  Future<void> saveSettings(ImportSettings s) async {
    settings.value = s;
    await store.saveImportSettings(s.encode());
    await refresh();
  }

  /// 刮削站点和默认地址。只要导入工具在就能列，不要求先选好文件夹。
  Future<List<ScraperSite>> sites() async {
    final t = tool.value;
    if (t == null) throw ImportToolException(problem.value ?? '导入工具不可用');
    await _writeSettings();
    return t.sites();
  }

  /// 只改代理（补演员头像页里改的；和刮削共用一个）。
  Future<void> saveProxy(String raw) async {
    final proxy = normalizeProxy(raw);
    if (proxy == settings.value.proxy) return;
    settings.value = settings.value.copyWith(proxy: proxy);
    await store.saveImportSettings(settings.value.encode());
  }
}
