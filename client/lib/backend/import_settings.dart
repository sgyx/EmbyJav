import 'dart:convert';

/// 导入与刮削的设置。在客户端「设置 → 导入与刮削」里改，存在本机；每次运行导入工具前写成 JSON 文件给它。
/// 字段和 backend/importer/service.py 的 settings_from_json、scraper_overrides 一一对应。
/// 以前分散在 .env 和 JavSP 的 config.yml 里（用户 2026-10-28 定：不要单独的配置文件）。
class ImportSettings {
  ImportSettings({
    this.incoming = '',
    this.library = '',
    this.proxy = '',
    this.subtitles = true,
    this.highresCover = true,
    this.translateEngine = '',
    this.translateAppId = '',
    this.translateKey = '',
    this.translateModel = '',
    this.translateUrl = '',
  });

  factory ImportSettings.fromJson(Map<String, dynamic> j) {
    final s = (j['scraper'] as Map?)?.cast<String, dynamic>() ?? const {};
    final t = (s['translate'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ImportSettings(
      incoming: j['incoming'] as String? ?? '',
      library: j['library'] as String? ?? '',
      proxy: s['proxy'] as String? ?? '',
      subtitles: s['subtitles'] as bool? ?? true,
      highresCover: s['highres_cover'] as bool? ?? true,
      translateEngine: t['engine'] as String? ?? '',
      translateAppId: t['app_id'] as String? ?? '',
      translateKey: t['api_key'] as String? ?? '',
      translateModel: t['model'] as String? ?? '',
      translateUrl: t['url'] as String? ?? '',
    );
  }

  factory ImportSettings.decode(String? raw) => raw == null || raw.isEmpty
      ? ImportSettings()
      : ImportSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  /// 迅雷下载到的文件夹（待导入），如 `Z:\临时`。
  final String incoming;

  /// 「视频」媒体库的文件夹，如 `Z:\视频`。必须和 [incoming] 在同一个共享里，移动才是瞬间的。
  final String library;

  /// 刮削用的代理，如 `http://127.0.0.1:7897`；空表示不用代理。
  final String proxy;
  final bool subtitles;
  final bool highresCover;

  /// 翻译引擎：空（不翻译）/ baidu / google / bing / claude / openai。
  final String translateEngine;
  final String translateAppId;
  final String translateKey;
  final String translateModel;
  final String translateUrl;

  /// 两个文件夹都设了才能导入。
  bool get ready => incoming.trim().isNotEmpty && library.trim().isNotEmpty;

  Map<String, dynamic> toJson({String? work}) => {
    'incoming': incoming.trim(),
    'library': library.trim(),
    'work': ?work,
    'scraper': {
      'proxy': proxy.trim(),
      'subtitles': subtitles,
      'highres_cover': highresCover,
      'translate': {
        'engine': translateEngine,
        if (translateAppId.isNotEmpty) 'app_id': translateAppId.trim(),
        if (translateKey.isNotEmpty) 'api_key': translateKey.trim(),
        if (translateModel.isNotEmpty) 'model': translateModel.trim(),
        if (translateUrl.isNotEmpty) 'url': translateUrl.trim(),
      },
    },
  };

  String encode() => jsonEncode(toJson());

  /// 写给导入工具的版本：带上工作目录（刮削的临时文件、预览里的修改放在程序自己的数据目录）。
  static String encodeWithWork(ImportSettings s, String? work) =>
      jsonEncode(s.toJson(work: work));

  ImportSettings copyWith({
    String? incoming,
    String? library,
    String? proxy,
    bool? subtitles,
    bool? highresCover,
    String? translateEngine,
    String? translateAppId,
    String? translateKey,
    String? translateModel,
    String? translateUrl,
  }) => ImportSettings(
    incoming: incoming ?? this.incoming,
    library: library ?? this.library,
    proxy: proxy ?? this.proxy,
    subtitles: subtitles ?? this.subtitles,
    highresCover: highresCover ?? this.highresCover,
    translateEngine: translateEngine ?? this.translateEngine,
    translateAppId: translateAppId ?? this.translateAppId,
    translateKey: translateKey ?? this.translateKey,
    translateModel: translateModel ?? this.translateModel,
    translateUrl: translateUrl ?? this.translateUrl,
  );
}
