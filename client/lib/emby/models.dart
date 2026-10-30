/// Emby 返回的条目，只保留客户端用得到的字段。
class EmbyItem {
  EmbyItem({
    required this.id,
    required this.name,
    required this.type,
    this.originalTitle,
    this.code,
    this.actors = const [],
    this.cast = const [],
    this.studios = const [],
    this.tags = const [],
    this.imageTags = const {},
    this.backdropTags = const [],
    this.positionTicks = 0,
    this.played = false,
    this.playCount = 0,
    this.lastPlayed,
    this.unplayedCount,
    this.childCount,
    this.runTimeTicks = 0,
    this.indexNumber,
    this.collectionType,
    this.path,
    this.dateCreated,
    this.premiereDate,
    this.seriesId,
  });

  factory EmbyItem.fromJson(Map<String, dynamic> j) {
    final userData = (j['UserData'] as Map?) ?? const {};
    final providerIds = (j['ProviderIds'] as Map?) ?? const {};
    return EmbyItem(
      id: j['Id'] as String,
      name: (j['Name'] as String?) ?? '',
      type: (j['Type'] as String?) ?? '',
      originalTitle: j['OriginalTitle'] as String?,
      // 番号来自 JavSP 写进 NFO 的 uniqueid type="num"，Emby 存成外部 ID。
      code: (providerIds['num'] ?? providerIds['Num']) as String?,
      actors: [
        for (final p in (j['People'] as List?) ?? const [])
          if ((p as Map)['Type'] == 'Actor') p['Name'] as String,
      ],
      cast: [
        for (final p in (j['People'] as List?) ?? const [])
          if ((p as Map)['Type'] == 'Actor')
            EmbyPerson(
              id: p['Id']?.toString() ?? '',
              name: p['Name'] as String,
              imageTag: p['PrimaryImageTag'] as String?,
            ),
      ],
      studios: [
        for (final s in (j['Studios'] as List?) ?? const [])
          (s as Map)['Name'] as String,
      ],
      // Emby 4.8 起标签在 TagItems，旧版本是 Tags；类型（Genres）也算标签。
      tags: {
        for (final t in (j['TagItems'] as List?) ?? const [])
          (t as Map)['Name'] as String,
        for (final t in (j['Tags'] as List?) ?? const []) t as String,
        for (final g in (j['Genres'] as List?) ?? const []) g as String,
      }.toList(),
      imageTags: {
        for (final e in ((j['ImageTags'] as Map?) ?? const {}).entries)
          e.key as String: e.value as String,
      },
      backdropTags: [
        for (final t in (j['BackdropImageTags'] as List?) ?? const [])
          t as String,
      ],
      positionTicks: (userData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0,
      played: (userData['Played'] as bool?) ?? false,
      playCount: (userData['PlayCount'] as num?)?.toInt() ?? 0,
      lastPlayed: DateTime.tryParse(
        userData['LastPlayedDate'] as String? ?? '',
      ),
      unplayedCount: (userData['UnplayedItemCount'] as num?)?.toInt(),
      childCount: ((j['RecursiveItemCount'] ?? j['ChildCount']) as num?)
          ?.toInt(),
      runTimeTicks: (j['RunTimeTicks'] as num?)?.toInt() ?? 0,
      indexNumber: (j['IndexNumber'] as num?)?.toInt(),
      collectionType: j['CollectionType'] as String?,
      path: j['Path'] as String?,
      dateCreated: DateTime.tryParse(j['DateCreated'] as String? ?? ''),
      premiereDate: DateTime.tryParse(j['PremiereDate'] as String? ?? ''),
      seriesId: j['SeriesId'] as String?,
    );
  }

  static List<EmbyItem> listFrom(dynamic body) {
    final items = body is Map ? body['Items'] as List : body as List;
    return [
      for (final j in items) EmbyItem.fromJson(j as Map<String, dynamic>),
    ];
  }

  final String id;
  final String name;
  final String type;
  final String? originalTitle;
  final String? code;
  final List<String> actors;
  final List<EmbyPerson> cast;
  final List<String> studios;
  final List<String> tags;
  final Map<String, String> imageTags;
  final List<String> backdropTags;
  final int positionTicks;
  final bool played;
  final int playCount;
  final DateTime? lastPlayed;

  /// 剧集（多段片）里还没看的分段数。
  final int? unplayedCount;

  /// 剧集（多段片）的分段总数。
  final int? childCount;
  final int runTimeTicks;
  final int? indexNumber;
  final String? collectionType;

  /// 文件路径（影片）或文件夹路径（剧集），用来识别 `-C`、`-4K` 等版本后缀。
  final String? path;
  final DateTime? dateCreated;
  final DateTime? premiereDate;
  final String? seriesId;

  bool get isMultiPart => type == 'Series';

  Duration get resumePosition => Duration(microseconds: positionTicks ~/ 10);

  Duration get runTime => Duration(microseconds: runTimeTicks ~/ 10);

  /// 卡片上显示的番号：优先用外部 ID，没有时用名称。
  String get displayCode => (code ?? name).toUpperCase();
}

/// Emby「扫描媒体库」计划任务（Key `RefreshLibrary`）的状态。
class LibraryScanState {
  const LibraryScanState({required this.running, this.lastEnd});

  final bool running;

  /// 上次扫描结束的时间（Emby 原样的字符串，只用来比较变没变）；从没扫过时为 null。
  final String? lastEnd;
}

/// 一次播放需要的信息：直传地址和上报进度用的会话标识。
class PlaybackTicket {
  PlaybackTicket({
    required this.itemId,
    required this.mediaSourceId,
    required this.playSessionId,
    required this.url,
    required this.container,
    required this.size,
    this.externalSubtitles = const [],
    this.videoCodec = '',
    this.videoWidth = 0,
    this.videoHeight = 0,
    this.runTimeTicks = 0,
  });

  final String itemId;
  final String mediaSourceId;
  final String playSessionId;
  final String url;
  final String container;
  final int size;

  /// 视频轨的编码（如 `hevc`）和宽高。宽高交给 EmbyJav VR（决定平面屏幕的比例）；
  /// 宽高还用来在打开之前判断这台设备放不放得动（`PlaybackSession.maxVideoPixels`）。
  final String videoCodec;
  final int videoWidth;
  final int videoHeight;
  final int runTimeTicks;

  Duration get runTime => Duration(microseconds: runTimeTicks ~/ 10);

  /// 带扩展名的直传地址（`/stream.mp4?…`）。外部播放器按扩展名认格式，Quest 实测用的就是这种。
  String get urlWithExtension {
    final u = Uri.parse(url);
    final ext = container.split(',').first;
    return ext.isEmpty ? url : u.replace(path: '${u.path}.$ext').toString();
  }

  /// 视频旁边的外挂字幕（如同名 `.srt`）。直传播放时播放器看不到它们，要单独加载。
  /// 视频文件里内嵌的字幕轨道由播放器自己识别，不在这里。
  final List<ExternalSubtitle> externalSubtitles;
}

/// Emby 识别到的一条外挂字幕。
class ExternalSubtitle {
  ExternalSubtitle({
    required this.index,
    required this.url,
    required this.label,
    this.language,
    this.isDefault = false,
  });

  final int index;
  final String url;
  final String label;
  final String? language;
  final bool isDefault;

  /// 中文字幕优先作为默认加载的那条。
  bool get isChinese {
    final lang = (language ?? '').toLowerCase();
    return const {
          'chi',
          'zho',
          'zh',
          'chs',
          'cht',
          'zh-cn',
          'zh-tw',
          'zh-hans',
          'zh-hant',
        }.contains(lang) ||
        label.contains('中') ||
        label.toLowerCase().contains('chinese');
  }
}

/// 作品里的一位演员。头像用 `/Items/{id}/Images/Primary` 取。
class EmbyPerson {
  EmbyPerson({required this.id, required this.name, this.imageTag});

  final String id;
  final String name;
  final String? imageTag;
}
