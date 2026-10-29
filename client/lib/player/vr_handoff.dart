import 'dart:convert';
import 'dart:io';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../platform.dart';

/// 投影。DeoVR 的写法：screenType dome = 180°，sphere = 360°，flat = 平面；stereoMode sbs = 左右，tb = 上下，off = 不是 3D。
/// [flat] 给普通片用：在 Quest 上交给 DeoVR 当大屏幕看（用户 2026-10-29 要的）。
enum VrProjection {
  dome180Sbs('dome', 'sbs', '180° 左右'),
  dome180Tb('dome', 'tb', '180° 上下'),
  sphere360Sbs('sphere', 'sbs', '360° 左右'),
  sphere360Tb('sphere', 'tb', '360° 上下'),
  flat('flat', 'off', '平面');

  const VrProjection(this.screenType, this.stereoMode, this.label);
  final String screenType;
  final String stereoMode;
  final String label;

  bool get is3d => this != flat;

  /// 写进文件名的投影标记（`_180_LR` 这类，DeoVR / 4XVR 等播放器通行的命名）。平面片不加。
  String get fileTag => switch (this) {
    dome180Sbs => '_180_LR',
    dome180Tb => '_180_TB',
    sphere360Sbs => '_360_LR',
    sphere360Tb => '_360_TB',
    flat => '',
  };
}

/// Quest 上能交出去的播放器。[package] 用来查装没装、指定由谁打开。
/// 4XVR 是 2026-10-29 用户要先验证的（`docs/client/quest_players.md`）：它能被「打开方式」选到、自动识别投影，
/// 但多段和进度回报都没有资料，所以和 Skybox 一样只交一段直传地址。
enum QuestPlayer {
  deoVr('DeoVR', 'com.deovr.gearvr'),
  skybox('Skybox', 'xyz.skybox.player.ovr'),
  fourXvr('4XVR', 'cn.vr4p.oculus4xvrplayerov'),

  /// 自己做的试验播放器（仓库的 `quest_player/`，2026-10-29 的最小可用版）：沉浸播放，自己把进度报回 Emby。
  embyJavVr('EmbyJav VR（试验）', 'com.localemby.vrplayer');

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

/// 把 VR 片交给 Quest 上的 DeoVR 播放（2026-10-27 实测定下的方案，见 docs/Quest测试流程.md）。
///
/// DeoVR 只认 `deovr://<JSON 地址>`，JSON 要能用 HTTP 读到。Quest 上没有别的服务，
/// 所以客户端自己在 127.0.0.1 上开一个小 HTTP 服务放 JSON（同一台设备上的应用都能访问本机回环地址）。
/// JSON 里的视频地址直接指向 Emby 直传，DeoVR 自己去 Emby 拉流。
///
/// DeoVR 不回报进度，所以不做续播：VR 片跳转成功就在 Emby 里标记已播放（方案 v2.8）。
/// 普通片不标（用户 2026-10-29 定）：普通片的续播靠 App 里直接播放，标了已看会把 Infuse 那边的续播位置清零。
class VrHandoff {
  VrHandoff._();
  static final instance = VrHandoff._();

  static final deoVrPackage = QuestPlayer.deoVr.package;

  HttpServer? _server;
  Map<String, String> _files = const {};
  int _serial = 0;

  /// JSON 服务一直开着、内容每次替换：DeoVR 启动后十几秒才来读，多段片还会在切段时再读各段的 JSON。
  Future<String> _base() async {
    final server = _server ??=
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
          ..listen(_handle);
    return 'http://127.0.0.1:${server.port}';
  }

  Future<void> _handle(HttpRequest request) async {
    final body = _files[request.uri.path];
    request.response.statusCode = body == null ? 404 : 200;
    request.response.headers.contentType = ContentType.json;
    if (body != null) request.response.write(body);
    await request.response.close();
  }

  /// 生成 DeoVR 要的 JSON：单段片是一个视频，多段片是片单（DeoVR 里能切段，播完自动接下一段）。
  /// 返回 `{路径: JSON}`；[base] 是 JSON 服务的地址，片单里的每一段要指回它。
  static Map<String, String> buildFiles({
    required String base,
    required String prefix,
    required String title,
    required List<PlaybackTicket> segments,
    required String thumbnailUrl,
    required VrProjection projection,
  }) {
    Map<String, Object> video(PlaybackTicket t, int index) => {
      'id': index,
      'title': segments.length == 1 ? title : '$title 第 $index 段',
      'videoLength': t.runTime.inSeconds,
      'is3d': projection.is3d,
      'screenType': projection.screenType,
      'stereoMode': projection.stereoMode,
      'thumbnailUrl': thumbnailUrl,
      'encodings': [
        {
          'name': switch (t.videoCodec.toLowerCase()) {
            'hevc' || 'h265' => 'h265',
            '' => 'h264',
            final c => c,
          },
          'videoSources': [
            {'resolution': t.videoHeight, 'url': t.urlWithExtension},
          ],
        },
      ],
    };

    final files = <String, String>{};
    for (var i = 0; i < segments.length; i++) {
      files['$prefix/part${i + 1}.json'] = jsonEncode(
        video(segments[i], i + 1),
      );
    }
    if (segments.length > 1) {
      files['$prefix/all.json'] = jsonEncode({
        'scenes': [
          {
            'name': title,
            'list': [
              for (var i = 0; i < segments.length; i++)
                {
                  'title': '$title 第 ${i + 1} 段',
                  'videoLength': segments[i].runTime.inSeconds,
                  'thumbnailUrl': thumbnailUrl,
                  'video_url': '$base$prefix/part${i + 1}.json',
                },
            ],
          },
        ],
      });
    }
    return files;
  }

  /// 交给 DeoVR。[segments] 按播放顺序；[markPlayedId] 是作品本身（多段片传剧集），null 表示不标已看（普通片）。
  Future<void> playInDeoVr({
    required EmbyClient client,
    required String title,
    required List<EmbyItem> segments,
    required String thumbnailUrl,
    required String? markPlayedId,
    VrProjection projection = VrProjection.dome180Sbs,
  }) async {
    if (!await AppPlatform.isInstalled(deoVrPackage)) {
      throw VrHandoffException('没有装 DeoVR，请在 Quest 商店安装 DeoVR Video Player');
    }
    final tickets = await Future.wait(
      segments.map((s) => client.playbackInfo(s.id)),
    );
    final base = await _base();
    // 每次换一个路径前缀，免得 DeoVR 用上一次缓存的 JSON
    final prefix = '/h${++_serial}';
    _files = buildFiles(
      base: base,
      prefix: prefix,
      title: title,
      segments: tickets,
      thumbnailUrl: thumbnailUrl,
      projection: projection,
    );
    final entry = tickets.length == 1 ? 'part1.json' : 'all.json';
    final ok = await AppPlatform.launch(
      'deovr://$base$prefix/$entry',
      package: deoVrPackage,
      clearTask: true,
    );
    if (!ok) throw VrHandoffException('DeoVR 没有响应跳转');
    if (markPlayedId != null) await client.markPlayed(markPlayedId);
  }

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
