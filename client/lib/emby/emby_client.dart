import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'models.dart';

/// Emby 接口层：登录、读片库、取播放地址、上报播放进度。
///
/// 只依赖 Emby 自己的 REST 接口，不做缓存；界面层和播放器层都通过它访问服务器。
class EmbyClient {
  EmbyClient({
    required String server,
    required this.deviceId,
    this.userId = '',
    this.token = '',
  }) : server = _normalize(server);

  /// Emby 后台「设备」里显示的应用名。
  static const clientName = 'EmbyJav';
  static const clientVersion = '0.1.0';

  /// 形如 `http://100.x.x.x:8096`，不带结尾的 `/` 和 `/emby`。
  final String server;
  final String deviceId;
  String userId;
  String token;

  /// 建立连接的超时。系统默认要等一分多钟；地址填错（比如在外面还用着内网地址）时要尽快告诉用户。
  static const connectTimeout = Duration(seconds: 10);

  /// 整个请求（含下载响应）的超时，兜底用。读片库每页 500 部，走 Tailscale 中转时一页要几秒，放宽些。
  static const requestTimeout = Duration(seconds: 60);

  /// 地址的规范写法，登录页记「最近用过的地址」时也用它去重。
  static String normalizeServer(String raw) => _normalize(raw);

  static String _normalize(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.toLowerCase().endsWith('/emby')) s = s.substring(0, s.length - 5);
    if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
    return s;
  }

  /// Emby 只在家里内网或 Tailscale 上访问，一律直连：不走系统里配置的 HTTP 代理。
  /// 代理转发 Tailscale 地址会返回空的 502（本机的 HTTP_PROXY=127.0.0.1:7890 就是这样）。
  final http.Client _http = IOClient(
    HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = connectTimeout,
  );

  String get _deviceName => Platform.localHostname;

  Map<String, String> get _headers {
    final auth = StringBuffer('Emby ')
      ..write(userId.isEmpty ? '' : 'UserId="$userId", ')
      ..write('Client="$clientName", Device="$_deviceName", ')
      ..write('DeviceId="$deviceId", Version="$clientVersion"');
    if (token.isNotEmpty) auth.write(', Token="$token"');
    return {
      'X-Emby-Authorization': auth.toString(),
      if (token.isNotEmpty) 'X-Emby-Token': token,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$server/emby$path').replace(queryParameters: query);

  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final res = await _send(_http.get(_uri(path, query), headers: _headers));
    return _decode(res);
  }

  /// 网络层的错误（超时、拒绝连接、找不到主机）统一换成 [EmbyUnreachableException]，
  /// 界面上显示人话，不显示 SocketException 原文。
  Future<http.Response> _send(Future<http.Response> request) async {
    try {
      return await request.timeout(requestTimeout);
    } on TimeoutException {
      throw EmbyUnreachableException(server, '连接超时');
    } on SocketException catch (e) {
      throw EmbyUnreachableException(server, _socketReason(e));
    } on HandshakeException {
      throw EmbyUnreachableException(server, '加密连接失败，地址开头是不是应该用 http://');
    } on http.ClientException catch (e) {
      final inner = e.toString();
      throw EmbyUnreachableException(
        server,
        inner.contains('timed out') ? '连接超时' : '网络请求失败',
      );
    }
  }

  /// 错误码几套都要认：macOS、Linux / 安卓，Windows 上 Dart 给的是 Win32 码（拒绝连接 1225，
  /// 2026-10-29 实测），Winsock 的 100xx 也一起认上。中文 Windows 的提示是中文（「远程计算机拒绝网络连接」），
  /// 按英文关键字认不出来；以前 Windows 版连不上时只显示「网络错误」，在 Windows 上跑单测才发现。
  static String _socketReason(SocketException e) {
    final code = e.osError?.errorCode;
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    if (code == 60 ||
        code == 110 ||
        code == 121 ||
        code == 10060 ||
        text.contains('timed out')) {
      return '连接超时';
    }
    if (code == 61 ||
        code == 111 ||
        code == 1225 ||
        code == 10061 ||
        text.contains('refused')) {
      return '对方拒绝连接，Emby 可能没在运行，或者端口不对';
    }
    if (text.contains('host lookup') || text.contains('nodename')) {
      return '找不到这个地址';
    }
    if (code == 51 ||
        code == 65 ||
        code == 101 ||
        code == 1231 ||
        code == 1232 ||
        code == 10051 ||
        code == 10065 ||
        text.contains('unreachable')) {
      return '网络不通';
    }
    return '网络错误';
  }

  Future<dynamic> _post(
    String path,
    Object body, [
    Map<String, String>? query,
  ]) async {
    final res = await _send(
      _http.post(_uri(path, query), headers: _headers, body: jsonEncode(body)),
    );
    return _decode(res);
  }

  dynamic _decode(http.Response res) {
    if (res.statusCode >= 400) {
      throw EmbyException(res.statusCode, utf8.decode(res.bodyBytes));
    }
    if (res.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<void> login(String username, String password) async {
    final body = await _post('/Users/AuthenticateByName', {
      'Username': username,
      'Pw': password,
    });
    token = body['AccessToken'] as String;
    userId = (body['User'] as Map)['Id'] as String;
  }

  /// 用已有的令牌验证一下（换了服务器地址时用：同一台 Emby 换个地址访问，令牌照样有效，不用再输密码）。
  Future<void> checkSession() => _get('/Users/$userId');

  Future<void> logout() async {
    try {
      await _post('/Sessions/Logout', {});
    } catch (_) {}
    token = '';
    userId = '';
  }

  /// 媒体库列表（「视频」「电影」等）。
  Future<List<EmbyItem>> views() async {
    final body = await _get('/Users/$userId/Views');
    return EmbyItem.listFrom(body);
  }

  /// 某个媒体库里的作品：单文件片是 Movie，多段片是 Series。
  static const _workFields =
      'ProviderIds,OriginalTitle,People,Studios,TagItems,Genres,UserData,'
      'DateCreated,PremiereDate,Path,RecursiveItemCount';

  /// 媒体库里的全部作品：单文件片是 Movie，多段片是 Series。分页读完。
  Future<List<EmbyItem>> allWorks(String parentId, {int pageSize = 500}) async {
    final all = <EmbyItem>[];
    while (true) {
      final body = await _get('/Users/$userId/Items', {
        'ParentId': parentId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _workFields,
        'StartIndex': '${all.length}',
        'Limit': '$pageSize',
      }) as Map<String, dynamic>;
      final page = EmbyItem.listFrom(body);
      all.addAll(page);
      final total = (body['TotalRecordCount'] as num?)?.toInt() ?? all.length;
      if (page.isEmpty || all.length >= total) return all;
    }
  }

  /// 全部合集（BoxSet）。合集不属于某个媒体库，调用方要按成员自己过滤。
  Future<List<EmbyItem>> collections() async {
    final body = await _get('/Users/$userId/Items', {
      'IncludeItemTypes': 'BoxSet',
      'Recursive': 'true',
      'Fields': 'ChildCount',
      'SortBy': 'SortName',
    });
    return EmbyItem.listFrom(body);
  }

  /// 合集里的条目 ID。只要 ID，不要图片和观看记录，一百多个合集一起读时省流量。
  Future<List<String>> collectionItemIds(String collectionId) async {
    final body = await _get('/Users/$userId/Items', {
      'ParentId': collectionId,
      'EnableImages': 'false',
      'EnableUserData': 'false',
    });
    return [for (final i in EmbyItem.listFrom(body)) i.id];
  }

  /// 让 Emby 扫描所有媒体库的变化（导入、撤回后调用）。要管理员账号，否则 Emby 返回 401 / 403。
  Future<void> refreshLibrary() => _post('/Library/Refresh', {});

  /// 「扫描媒体库」计划任务现在的状态；读不到这个任务时返回 null。
  /// `/Library/Refresh` 只是把任务排上就回 204，什么时候扫完要看这个任务。
  Future<LibraryScanState?> libraryScanState() async {
    final body = await _get('/ScheduledTasks');
    for (final t in (body as List?) ?? const []) {
      final task = t as Map;
      if (task['Key'] != 'RefreshLibrary') continue;
      return LibraryScanState(
        running: task['State'] == 'Running' || task['State'] == 'Cancelling',
        lastEnd:
            (task['LastExecutionResult'] as Map?)?['EndTimeUtc'] as String?,
      );
    }
    return null;
  }

  /// 让 Emby 扫描，再等这次扫描结束。扫完返回 true；[timeout] 内没扫完、或读不到任务状态返回 false。
  /// 通知失败（不是管理员、连不上）照常抛出。
  ///
  /// 判「扫完」用的是任务的上次结束时间变了，不拿本机时间和 NAS 时间比（两边的钟不一定准）。
  /// 2026-10-29 实测：导入 3 部后扫描 41 秒，扫完新片就在 Emby 里了。
  Future<bool> refreshLibraryAndWait({
    Duration timeout = const Duration(minutes: 5),
    Duration interval = const Duration(seconds: 3),
  }) async {
    String? before;
    try {
      before = (await libraryScanState())?.lastEnd;
    } catch (_) {
      // 读不到也照样通知扫描，后面按超时处理
    }
    await refreshLibrary();
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(interval);
      try {
        final s = await libraryScanState();
        if (s != null && !s.running && s.lastEnd != before) return true;
      } catch (_) {
        // 偶尔一次读失败（比如 NAS 忙）不算，接着等
      }
    }
    return false;
  }

  /// 标记为已播放。多段片传剧集 ID，Emby 会把每一段都标上。
  /// VR 片交给 4XVR / Skybox 播放时用：它们不回报进度，跳转时就算看过（方案 v2.8）。
  Future<void> markPlayed(String itemId) =>
      _post('/Users/$userId/PlayedItems/$itemId', {});

  /// 当前账号是不是 Emby 管理员。改演员头像、让 Emby 扫描片库都要管理员。
  Future<bool> isAdministrator() async {
    final body = await _get('/Users/$userId') as Map<String, dynamic>;
    return (body['Policy'] as Map?)?['IsAdministrator'] == true;
  }

  /// 主图存在哪：本地文件路径，或者只是一个外部网址。没有主图时返回 null。
  Future<String?> primaryImagePath(String itemId) async {
    final body = await _get('/Items/$itemId/Images');
    for (final i in (body as List?) ?? const []) {
      if ((i as Map)['ImageType'] == 'Primary') return '${i['Path'] ?? ''}';
    }
    return null;
  }

  /// Emby 实际取一次主图。外部网址的图是 Emby 现去取的，NAS 连不上那个网站时返回 500 或一直等到超时。
  Future<bool> primaryImageWorks(String itemId) async {
    try {
      final res = await _http
          .get(
            _uri('/Items/$itemId/Images/Primary', {'maxWidth': '60'}),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 30));
      return res.statusCode == 200;
    } on TimeoutException {
      return false;
    }
  }

  /// 上传主图（演员头像）。Emby 这个接口要的请求体是 base64 文本，不是图片原始字节。要管理员账号。
  Future<void> uploadPrimaryImage(
    String itemId,
    List<int> image,
    String contentType,
  ) async {
    // 用字节而不是字符串作请求体：传字符串时 http 包会在 Content-Type 后面加 charset
    final res = await _send(
      _http.post(
        _uri('/Items/$itemId/Images/Primary'),
        headers: {..._headers, 'Content-Type': contentType},
        body: utf8.encode(base64Encode(image)),
      ),
    );
    _decode(res);
  }

  /// 删除主图（撤回补的头像）。有的 Emby 版本不收 DELETE，退回 POST …/Delete。
  Future<void> deletePrimaryImage(String itemId) async {
    final uri = _uri('/Items/$itemId/Images/Primary');
    var res = await _send(_http.delete(uri, headers: _headers));
    if (res.statusCode == 405) {
      res = await _send(
        _http.post(
          _uri('/Items/$itemId/Images/Primary/Delete'),
          headers: _headers,
        ),
      );
    }
    _decode(res);
  }

  /// 本程序在 Emby 里按用户存的自定义设置（Emby 的 DisplayPreferences.CustomPrefs，键值都是字符串）。
  /// 没有自己的服务器时，靠它让手机、Mac、Windows 看到同一份数据（想要清单、订阅）。
  /// 用自己的 Id 和 Client 名，不会碰到 Emby 网页端自己的设置。
  static const _prefsClient = 'embyjav';

  Future<Map<String, String>> customPrefs(String id) async {
    final body = await _get('/DisplayPreferences/$id', {
      'UserId': userId,
      'Client': _prefsClient,
    });
    final prefs = (body as Map?)?['CustomPrefs'] as Map?;
    return {
      for (final e in (prefs ?? const {}).entries) '${e.key}': '${e.value}',
    };
  }

  /// 整份替换 [id] 下的自定义设置。Emby 的接口要完整的对象，先读回来再改 CustomPrefs。
  Future<void> saveCustomPrefs(String id, Map<String, String> prefs) async {
    final query = {'UserId': userId, 'Client': _prefsClient};
    final current =
        (await _get('/DisplayPreferences/$id', query) as Map?)
            ?.cast<String, dynamic>() ??
        <String, dynamic>{};
    await _post('/DisplayPreferences/$id', {
      ...current,
      'Id': id,
      'Client': _prefsClient,
      'CustomPrefs': prefs,
    }, query);
  }

  /// 看到一半的条目（影片或多段片的某一段），最近播放的在前。
  Future<List<EmbyItem>> resumeItems(String parentId, {int limit = 40}) async {
    final body = await _get('/Users/$userId/Items/Resume', {
      'ParentId': parentId,
      'Recursive': 'true',
      'MediaTypes': 'Video',
      'Limit': '$limit',
      'Fields': 'UserData,ProviderIds',
    });
    return EmbyItem.listFrom(body);
  }

  /// 多段片的各个分段。
  Future<List<EmbyItem>> segments(String seriesId) async {
    final body = await _get('/Shows/$seriesId/Episodes', {
      'UserId': userId,
      'Fields': 'UserData,MediaSources',
    });
    return EmbyItem.listFrom(body);
  }

  Future<EmbyItem> item(String id) async {
    final body = await _get('/Users/$userId/Items/$id');
    return EmbyItem.fromJson(body as Map<String, dynamic>);
  }

  /// 横版封面（fanart）；没有时退回竖版海报。
  String backdropUrl(EmbyItem item, {int maxWidth = 800}) {
    if (item.backdropTags.isEmpty) return imageUrl(item, maxWidth: maxWidth);
    return _uri('/Items/${item.id}/Images/Backdrop/0', {
      'maxWidth': '$maxWidth',
      'tag': item.backdropTags.first,
      'quality': '90',
    }).toString();
  }

  /// 演员头像；Emby 里没有头像时返回 null。
  String? personImageUrl(EmbyPerson person, {int maxWidth = 200}) {
    if (person.id.isEmpty || person.imageTag == null) return null;
    return _uri('/Items/${person.id}/Images/Primary', {
      'maxWidth': '$maxWidth',
      'tag': person.imageTag!,
      'quality': '90',
    }).toString();
  }

  String imageUrl(
    EmbyItem item, {
    int maxWidth = 400,
    String type = 'Primary',
  }) {
    final tag = item.imageTags[type];
    return _uri('/Items/${item.id}/Images/$type', {
      'maxWidth': '$maxWidth',
      'tag': ?tag,
      'quality': '90',
    }).toString();
  }

  /// 取播放会话：媒体源 ID 和 PlaySessionId，上报进度时要带上。
  Future<PlaybackTicket> playbackInfo(String itemId) async {
    final body = await _post('/Items/$itemId/PlaybackInfo', {}, {
      'UserId': userId,
      'IsPlayback': 'true',
      'AutoOpenLiveStream': 'false',
    }) as Map<String, dynamic>;
    final sources = (body['MediaSources'] as List?) ?? const [];
    if (sources.isEmpty) throw EmbyException(0, '没有可用的媒体源');
    final source = sources.first as Map<String, dynamic>;
    final sourceId = source['Id'] as String;
    final playSessionId = (body['PlaySessionId'] as String?) ?? '';
    final video = ((source['MediaStreams'] as List?) ?? const [])
        .cast<Map>()
        .where((m) => m['Type'] == 'Video')
        .firstOrNull;
    // 原始文件直传（Static=true）：不经过 Emby 转码，解码交给 media_kit。
    final url = _uri('/Videos/$itemId/stream', {
      'Static': 'true',
      'MediaSourceId': sourceId,
      'PlaySessionId': playSessionId,
      'DeviceId': deviceId,
      'api_key': token,
    }).toString();
    return PlaybackTicket(
      itemId: itemId,
      mediaSourceId: sourceId,
      playSessionId: playSessionId,
      url: url,
      container: source['Container'] as String? ?? '',
      size: (source['Size'] as num?)?.toInt() ?? 0,
      videoCodec: (video?['Codec'] as String?) ?? '',
      videoWidth: (video?['Width'] as num?)?.toInt() ?? 0,
      videoHeight: (video?['Height'] as num?)?.toInt() ?? 0,
      runTimeTicks: (source['RunTimeTicks'] as num?)?.toInt() ?? 0,
      externalSubtitles: [
        for (final stream in (source['MediaStreams'] as List?) ?? const [])
          if ((stream as Map)['Type'] == 'Subtitle' &&
              stream['IsExternal'] == true &&
              stream['IsTextSubtitleStream'] != false)
            _externalSubtitle(itemId, sourceId, stream),
      ],
    );
  }

  /// 外挂字幕由 Emby 按原格式提供：`/Videos/{id}/{媒体源}/Subtitles/{序号}/Stream.{格式}`。
  ExternalSubtitle _externalSubtitle(
    String itemId,
    String sourceId,
    Map stream,
  ) {
    final index = (stream['Index'] as num).toInt();
    final codec = ((stream['Codec'] as String?) ?? 'srt').toLowerCase();
    final format = switch (codec) {
      'subrip' || 'srt' => 'srt',
      'ass' || 'ssa' => 'ass',
      'webvtt' || 'vtt' => 'vtt',
      _ => codec,
    };
    final url = _uri(
      '/Videos/$itemId/$sourceId/Subtitles/$index/Stream.$format',
      {'api_key': token},
    ).toString();
    final language = stream['Language'] as String?;
    final title =
        (stream['DisplayTitle'] as String?) ??
        (stream['Title'] as String?) ??
        language ??
        '外挂字幕';
    return ExternalSubtitle(
      index: index,
      url: url,
      label: title,
      language: language,
      isDefault: stream['IsDefault'] == true,
    );
  }

  Map<String, Object> _progressBody(
    PlaybackTicket t,
    Duration position, {
    bool paused = false,
    String? event,
  }) => {
    'ItemId': t.itemId,
    'MediaSourceId': t.mediaSourceId,
    'PlaySessionId': t.playSessionId,
    'PositionTicks': position.inMicroseconds * 10,
    'IsPaused': paused,
    'CanSeek': true,
    'PlayMethod': 'DirectStream',
    'EventName': ?event,
  };

  Future<void> reportStart(PlaybackTicket t, Duration position) =>
      _post('/Sessions/Playing', _progressBody(t, position));

  Future<void> reportProgress(
    PlaybackTicket t,
    Duration position, {
    required bool paused,
    String event = 'timeupdate',
  }) => _post(
    '/Sessions/Playing/Progress',
    _progressBody(t, position, paused: paused, event: event),
  );

  Future<void> reportStopped(PlaybackTicket t, Duration position) =>
      _post('/Sessions/Playing/Stopped', _progressBody(t, position));
}

/// 连不上服务器：地址不对、网络不通、Emby 没在运行。和 [EmbyException]（服务器回了错误）区分开，
/// 因为处理方式不同：连不上时要让用户换地址（在家用内网地址，在外面用 Tailscale 地址）。
class EmbyUnreachableException implements Exception {
  EmbyUnreachableException(this.server, this.reason);

  final String server;
  final String reason;

  String get host => Uri.tryParse(server)?.authority ?? server;

  @override
  String toString() => '连不上 Emby（$host）：$reason';
}

class EmbyException implements Exception {
  EmbyException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => switch (status) {
    401 => '登录已失效或账号密码错误',
    502 || 504 when message.isEmpty => 'Emby 返回错误 $status：请求可能被代理拦截，或服务器不可达',
    // Emby 出错时可能返回一大段英文堆栈，只留第一行，太长再截断
    _ => 'Emby 返回错误 $status：${_firstLine(message)}',
  };

  static String _firstLine(String s) {
    final line = s.split('\n').first.trim();
    return line.length > 120 ? '${line.substring(0, 120)}…' : line;
  }
}
