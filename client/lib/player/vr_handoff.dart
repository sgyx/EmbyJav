import 'dart:convert';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../platform.dart';

/// 投影。名字（`dome180Sbs` 等）原样传给 EmbyJav VR（`quest_player/…/PlayRequest.kt` 的 `Projection.from`），不能改。
/// [flat] 给普通片用：在 Quest 上交给播放器当大屏幕看。
enum VrProjection {
  dome180Sbs('180° 左右'),
  dome180Tb('180° 上下'),
  sphere360Sbs('360° 左右'),
  sphere360Tb('360° 上下'),
  flat('平面');

  const VrProjection(this.label);
  final String label;

  bool get is3d => this != flat;

  /// 写进文件名的投影标记（`_180_LR` 这类，4XVR、Skybox 等播放器通行的命名）。平面片不加。
  String get fileTag => switch (this) {
    dome180Sbs => '_180_LR',
    dome180Tb => '_180_TB',
    sphere360Sbs => '_360_LR',
    sphere360Tb => '_360_TB',
    flat => '',
  };
}

/// Quest 上能交出去的播放器。[package] 用来查装没装、指定由谁打开。
/// 用户 2026-10-29 实测后定：EmbyJav VR 为主，4XVR 兜底，Skybox 备选，DeoVR 不用了。
/// 4XVR、Skybox 用「打开方式」交一段直传地址，不回报进度（4XVR 自己连 Emby 时会报，那是它自己的入口）。
enum QuestPlayer {
  /// 自己做的沉浸播放器（仓库的 `quest_player/`）：多段接着播、自己把进度报回 Emby，所以能续播。
  embyJavVr('EmbyJav VR', 'com.localemby.vrplayer'),
  fourXvr('4XVR', 'cn.vr4p.oculus4xvrplayerov'),
  skybox('Skybox', 'xyz.skybox.player.ovr');

  const QuestPlayer(this.label, this.package);
  final String label;
  final String package;
}

class VrHandoffException implements Exception {
  VrHandoffException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 把片交给 Quest 上的播放器：自己做的 EmbyJav VR（`quest_player/`，会把进度报回 Emby），
/// 或者用 VIEW 交给 4XVR / Skybox（只交一段直传地址，它们不回报进度）。
///
/// DeoVR 不再用（用户 2026-10-29 定）：它的 `deovr://` + 本机 JSON 服务、片单都删了，见 `docs/方案.md` 第 15 节末尾。
/// 交给 4XVR / Skybox 时 VR 片在 Emby 里标已看（它们不回报进度，至少留个「看过」）；
/// 普通片不标：普通片的续播靠 App 里直接播放，标了已看会把 Infuse 那边的续播位置清零（用户 2026-10-29 定）。
class VrHandoff {
  VrHandoff._();
  static final instance = VrHandoff._();

  /// 交给自己做的试验播放器的地址：`embyjavvr://play?d=<base64url(JSON)>`，格式和
  /// `quest_player/…/PlayRequest.kt` 对应。里面带着令牌，只在本机两个 App 之间传。
  /// 每段都先取过 PlaybackInfo：上报进度要用各段自己的 PlaySessionId。
  static String vrPlayerUri({
    required EmbyClient client,
    required String title,
    required List<PlaybackTicket> segments,
    required VrProjection projection,
    int startIndex = 0,
    Duration start = Duration.zero,
  }) {
    final payload = {
      'server': client.server,
      'token': client.token,
      'userId': client.userId,
      'deviceId': client.deviceId,
      'title': title,
      'projection': projection.name,
      'startIndex': startIndex,
      'startTicks': start.inMicroseconds * 10,
      'segments': [
        for (final t in segments)
          {
            'itemId': t.itemId,
            'mediaSourceId': t.mediaSourceId,
            'playSessionId': t.playSessionId,
            'url': t.urlWithExtension,
            'runTimeTicks': t.runTimeTicks,
            'width': t.videoWidth,
            'height': t.videoHeight,
            // 外挂字幕（同名 .srt 这类）：直传时播放器看不到，要单独加载。内嵌字幕播放器自己认
            'subtitles': [
              for (final s in t.externalSubtitles)
                {
                  'url': s.url,
                  'label': s.label,
                  'language': s.language ?? '',
                  'chinese': s.isChinese,
                },
            ],
          },
      ],
    };
    // 去掉补位的 `=`：放在查询参数里不用再转义，安卓的 Base64 解码不要求补位
    final d = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return 'embyjavvr://play?d=$d';
  }

  /// 交给自己做的试验播放器。[startIndex] / [start] 是续播位置：它会把进度报回 Emby，所以能续播，也不用这里标已看。
  Future<void> playInVrPlayer({
    required EmbyClient client,
    required String title,
    required List<EmbyItem> segments,
    required VrProjection projection,
    int startIndex = 0,
    Duration start = Duration.zero,
  }) async {
    final package = QuestPlayer.embyJavVr.package;
    if (!await AppPlatform.isInstalled(package)) {
      throw VrHandoffException('没有装 EmbyJav VR 试验播放器（quest_player 编出来的包）');
    }
    final tickets = await Future.wait(
      segments.map((s) => client.playbackInfo(s.id)),
    );
    final ok = await AppPlatform.launch(
      vrPlayerUri(
        client: client,
        title: title,
        segments: tickets,
        projection: projection,
        startIndex: startIndex,
        start: start,
      ),
      package: package,
    );
    if (!ok) throw VrHandoffException('EmbyJav VR 没有响应');
  }

  /// 直传地址的文件名换成「名字 + 投影标记」：`/Videos/{id}/SIVR-003_180_LR.mp4?…`。
  /// 4XVR 按文件名认投影，原来的 `stream.mp4` 认不出，180° 左右的片显示成平面 3D 屏幕（2026-10-29 Quest 实测）；
  /// 带上 `_180_LR` 后就是 180° 半球（同一晚实测）。Emby 不管文件名这一段写什么，照样直传。
  static String hintedUrl(
    PlaybackTicket t,
    VrProjection projection,
    String name,
  ) {
    final u = Uri.parse(t.urlWithExtension);
    final dot = u.path.lastIndexOf('.');
    final ext = dot > u.path.lastIndexOf('/') ? u.path.substring(dot) : '';
    final dir = u.path.substring(0, u.path.lastIndexOf('/') + 1);
    // 只留字母数字和横杠：番号以外的字符放进路径要转义，有的播放器解析文件名时会出错
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9-]+'), '-');
    return u
        .replace(
          path:
              '$dir${safe.isEmpty ? 'stream' : safe}${projection.fileTag}$ext',
        )
        .toString();
  }

  /// 备选：用 VIEW + video/mp4 把一段的直传地址交给 Skybox / 4XVR，只能一次一段。
  /// 投影写在文件名里让它们自己认（[hintedUrl]；4XVR 实测有效，Skybox 没测过，认不出时要在里面手动选「3D 左右 + 180°」）。
  /// [markPlayedId] 为 null 时不标已看（普通片）。
  Future<void> playByView({
    required QuestPlayer player,
    required EmbyClient client,
    required EmbyItem segment,
    required String? markPlayedId,
    required String title,
    VrProjection projection = VrProjection.dome180Sbs,
  }) async {
    if (!await AppPlatform.isInstalled(player.package)) {
      throw VrHandoffException('没有装 ${player.label}');
    }
    final ticket = await client.playbackInfo(segment.id);
    final ok = await AppPlatform.launch(
      hintedUrl(ticket, projection, title),
      package: player.package,
      type: 'video/mp4',
    );
    if (!ok) throw VrHandoffException('${player.label} 没有响应');
    if (markPlayedId != null) await client.markPlayed(markPlayedId);
  }
}
