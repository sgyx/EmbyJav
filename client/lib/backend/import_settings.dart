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
    this.sites = const {},
  });

  factory ImportSettings.fromJson(Map<String, dynamic> j) {
    final s = (j['scraper'] as Map?)?.cast<String, dynamic>() ?? const {};
    final t = (s['translate'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ImportSettings(
      incoming: j['incoming'] as String? ?? '',
      library: j['library'] as String? ?? '',
      proxy: normalizeProxy(s['proxy'] as String? ?? ''),
      subtitles: s['subtitles'] as bool? ?? true,
      highresCover: s['highres_cover'] as bool? ?? true,
      translateEngine: t['engine'] as String? ?? '',
      translateAppId: t['app_id'] as String? ?? '',
      translateKey: t['api_key'] as String? ?? '',
      translateModel: t['model'] as String? ?? '',
      translateUrl: t['url'] as String? ?? '',
      sites: {
        for (final e in ((s['sites'] as Map?) ?? const {}).entries)
          '${e.key}': SiteSetting.fromJson(
            (e.value as Map).cast<String, dynamic>(),
          ),
      },
    );
  }

  factory ImportSettings.decode(String? raw) => raw == null || raw.isEmpty
      ? ImportSettings()
      : ImportSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  /// 迅雷下载到的文件夹（待导入），如 `Z:\临时`。
  final String incoming;

  /// 「视频」媒体库的文件夹，如 `Z:\视频`。必须和 [incoming] 在同一个共享里，移动才是瞬间的。
  final String library;

  /// 刮削用的代理，如 `127.0.0.1:7897`（存的是 [normalizeProxy] 之后的写法）；空表示不用代理。
  final String proxy;
  final bool subtitles;
  final bool highresCover;

  /// 翻译引擎：空（不翻译）/ baidu / google / bing / claude / openai。
  final String translateEngine;
  final String translateAppId;
  final String translateKey;
  final String translateModel;
  final String translateUrl;

  /// 刮削站点：只存改过的（地址、关掉）。站点 id 和默认地址由导入工具给（`sites` 命令）。
  final Map<String, SiteSetting> sites;

  /// 两个文件夹都设了才能导入。
  bool get ready => incoming.trim().isNotEmpty && library.trim().isNotEmpty;

  Map<String, dynamic> toJson({String? work}) => {
    'incoming': incoming.trim(),
    'library': library.trim(),
    'work': ?work,
    'scraper': {
      'proxy': normalizeProxy(proxy),
      'subtitles': subtitles,
      'highres_cover': highresCover,
      'translate': {
        'engine': translateEngine,
        if (translateAppId.isNotEmpty) 'app_id': translateAppId.trim(),
        if (translateKey.isNotEmpty) 'api_key': translateKey.trim(),
        if (translateModel.isNotEmpty) 'model': translateModel.trim(),
        if (translateUrl.isNotEmpty) 'url': translateUrl.trim(),
      },
      'sites': {
        for (final e in sites.entries)
          if (!e.value.isDefault) e.key: e.value.toJson(),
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
    Map<String, SiteSetting>? sites,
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
    sites: sites ?? this.sites,
  );
}

/// 代理的存法：不要求用户写 `http://`（用户 2026-10-28 定），存成 `127.0.0.1:7897`。
/// `http://`、`https://` 都去掉：Clash 这类本地代理软件都是 HTTP 代理，写成 https 时刮削全部连不上
/// （2026-10-28 Windows 实测）。用的时候各自补上 `http://`（导入工具的 normalize_proxy、[proxyRule]）。
/// `socks5://` 之类的原样留着。
String normalizeProxy(String raw) {
  var p = raw.trim();
  while (p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final m = RegExp(r'^https?://', caseSensitive: false).firstMatch(p);
  return m == null ? p : p.substring(m.end);
}

/// 一个刮削站点改过的设置。地址空表示用默认地址。
class SiteSetting {
  const SiteSetting({this.url = '', this.enabled = true});

  factory SiteSetting.fromJson(Map<String, dynamic> j) => SiteSetting(
    url: j['url'] as String? ?? '',
    enabled: j['enabled'] as bool? ?? true,
  );

  final String url;
  final bool enabled;

  bool get isDefault => url.trim().isEmpty && enabled;

  Map<String, dynamic> toJson() => {
    if (url.trim().isNotEmpty) 'url': url.trim(),
    if (!enabled) 'enabled': false,
  };
}
