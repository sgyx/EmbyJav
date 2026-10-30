import 'package:flutter/material.dart';

import '../emby/models.dart';
import '../library/work.dart';
import '../player/vr_handoff.dart';
import 'app_shell.dart';

/// 投影按标签判断（docs/emby/library_conventions.md：默认 180° 左右分屏，例外的片打标签）。
/// 普通片是平面。
VrProjection projectionOf(Work work) {
  if (!work.isVr) return VrProjection.flat;
  final tags = {
    for (final t in work.tags) t.toUpperCase().replaceAll('_', '-'),
  };
  final is360 = tags.any((t) => t.startsWith('VR360') || t == '360');
  final topBottom = tags.any((t) => t.endsWith('-TB') || t == 'TB');
  return switch ((is360, topBottom)) {
    (true, true) => VrProjection.sphere360Tb,
    (true, false) => VrProjection.sphere360Sbs,
    (false, true) => VrProjection.dome180Tb,
    (false, false) => VrProjection.dome180Sbs,
  };
}

/// 在 Quest 上把作品交给 EmbyJav VR（或 4XVR、Skybox）。[segments] 是要播的分段，单文件片就是它本身；
/// EmbyJav VR 拿全部分段，从 [startIndex] 段的 [start] 处接着播；4XVR、Skybox 一次只能放一段，只取第一段。
/// 跳转期间显示提示，失败时弹出原因。普通片也能交（平面投影），但不标已看（见 VrHandoff）。
Future<void> handOffVr(
  BuildContext context, {
  required AppServices services,
  required Work work,
  required WorkVersion version,
  required List<EmbyItem> segments,
  required QuestPlayer player,
  int startIndex = 0,
  Duration start = Duration.zero,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text('正在打开 ${player.label}…'),
      duration: const Duration(seconds: 6),
    ),
  );
  final client = services.client;
  final markPlayedId = work.isVr ? version.item.id : null;
  try {
    if (player == QuestPlayer.embyJavVr) {
      await VrHandoff.instance.playInVrPlayer(
        client: client,
        title: work.code,
        segments: segments,
        projection: projectionOf(work),
        startIndex: startIndex,
        start: start,
      );
    } else {
      await VrHandoff.instance.playByView(
        player: player,
        client: client,
        segment: segments.first,
        markPlayedId: markPlayedId,
        title: work.code,
        projection: projectionOf(work),
      );
    }
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$e')));
  }
}
