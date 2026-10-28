import 'package:flutter/material.dart';

import '../emby/models.dart';
import '../library/work.dart';
import '../player/vr_handoff.dart';
import 'app_shell.dart';

/// 投影按标签判断（docs/emby/library_conventions.md：默认 180° 左右分屏，例外的片打标签）。
VrProjection projectionOf(Work work) {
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

/// 在 Quest 上把作品交给 DeoVR（或 Skybox）。[segments] 是要播的分段，单文件片就是它本身。
/// 跳转期间显示提示，失败时弹出原因。
Future<void> handOffVr(
  BuildContext context, {
  required AppServices services,
  required Work work,
  required WorkVersion version,
  required List<EmbyItem> segments,
  bool skybox = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text(skybox ? '正在打开 Skybox…' : '正在打开 DeoVR，十几秒后开始播放…'),
      duration: const Duration(seconds: 6),
    ),
  );
  final client = services.client;
  try {
    if (skybox) {
      await VrHandoff.instance.playInSkybox(
        client: client,
        segment: segments.first,
        markPlayedId: version.item.id,
      );
    } else {
      await VrHandoff.instance.playInDeoVr(
        client: client,
        title: work.code,
        segments: segments,
        thumbnailUrl: client.imageUrl(version.item, maxWidth: 600),
        markPlayedId: version.item.id,
        projection: projectionOf(work),
      );
    }
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$e')));
  }
}
