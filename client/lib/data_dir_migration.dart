import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 2026-10-28 程序名从 localemby 改成 EmbyJav（`windows/runner/Runner.rc` 的 ProductName），
/// Windows 上 path_provider 的目录跟着变了：`%APPDATA%\com.localemby\localemby` → `…\EmbyJav`
/// （缓存目录 `%LOCALAPPDATA%\…` 同理）。不搬的话升级后要重新登录，导入设置、补头像的撤回清单都找不到。
/// 要在第一次读 SharedPreferences 之前调（Windows 上它存在这个目录里的 shared_preferences.json）。
Future<void> migrateOldWindowsDirs() async {
  if (!Platform.isWindows) return;
  for (final get in [
    getApplicationSupportDirectory,
    getApplicationCacheDirectory,
  ]) {
    try {
      final now = await get();
      final old = Directory(
        '${now.parent.path}${Platform.pathSeparator}localemby',
      );
      if (old.path == now.path || !old.existsSync()) continue;
      moveMissing(old, now);
    } catch (_) {
      // 搬不了就算了：最多是要重新登录，不能因此打不开程序
    }
  }
}

/// 把 [old] 里 [now] 没有的东西搬过去（同一个盘，改名是瞬间的，缓存里几百 MB 的图片也不用复制）。
/// 新目录里已有的不覆盖：说明用户已经在新版里重新设置过，以新的为准。搬空了就删掉旧目录，下次启动不再检查。
void moveMissing(Directory old, Directory now) {
  now.createSync(recursive: true);
  for (final e in old.listSync()) {
    final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    final target = '${now.path}${Platform.pathSeparator}$name';
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      continue;
    }
    try {
      e.renameSync(target);
    } on FileSystemException {
      // 被别的程序占用之类：留在旧目录，不影响启动
    }
  }
  try {
    if (old.listSync().isEmpty) old.deleteSync();
  } on FileSystemException {
    // 删不掉也没关系
  }
}
