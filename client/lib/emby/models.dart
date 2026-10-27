/// Emby 返回的条目，只保留客户端用得到的字段。
class EmbyItem {
  EmbyItem({
    required this.id,
    required this.name,
    required this.type,
    this.originalTitle,
    this.code,
    this.actors = const [],
    this.studios = const [],
    this.imageTags = const {},
    this.positionTicks = 0,
    this.played = false,
    this.runTimeTicks = 0,
    this.indexNumber,
    this.collectionType,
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
      studios: [
        for (final s in (j['Studios'] as List?) ?? const [])
          (s as Map)['Name'] as String,
      ],
      imageTags: {
        for (final e in ((j['ImageTags'] as Map?) ?? const {}).entries)
          e.key as String: e.value as String,
      },
      positionTicks: (userData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0,
      played: (userData['Played'] as bool?) ?? false,
      runTimeTicks: (j['RunTimeTicks'] as num?)?.toInt() ?? 0,
      indexNumber: (j['IndexNumber'] as num?)?.toInt(),
      collectionType: j['CollectionType'] as String?,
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
  final List<String> studios;
  final Map<String, String> imageTags;
  final int positionTicks;
  final bool played;
  final int runTimeTicks;
  final int? indexNumber;
  final String? collectionType;

  bool get isMultiPart => type == 'Series';

  Duration get resumePosition => Duration(microseconds: positionTicks ~/ 10);

  Duration get runTime => Duration(microseconds: runTimeTicks ~/ 10);

  /// 卡片上显示的番号：优先用外部 ID，没有时用名称。
  String get displayCode => (code ?? name).toUpperCase();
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
  });

  final String itemId;
  final String mediaSourceId;
  final String playSessionId;
  final String url;
  final String container;
  final int size;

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
