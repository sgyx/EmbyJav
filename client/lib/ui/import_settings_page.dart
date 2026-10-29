import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../backend/import_settings.dart';
import '../backend/import_tool.dart' show ScraperSite;
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置 → 导入与刮削。以前在 .env 和 JavSP 的 config.yml 里的东西都在这里（用户 2026-10-28 定）。
/// 只放普通人需要改的：两个文件夹、代理、字幕、高清封面、翻译、站点地址。数据源顺序等用刮削的默认值。
class ImportSettingsPage extends StatefulWidget {
  const ImportSettingsPage({super.key, required this.services});

  final AppServices services;

  @override
  State<ImportSettingsPage> createState() => _ImportSettingsPageState();
}

const _engines = [
  ('', '不翻译'),
  ('baidu', '百度'),
  ('google', 'Google'),
  ('bing', '必应'),
  ('claude', 'Claude'),
  ('openai', 'OpenAI 兼容'),
];

class _ImportSettingsPageState extends State<ImportSettingsPage> {
  late ImportSettings _s = widget.services.imports.settings.value;
  late final _incoming = TextEditingController(text: _s.incoming);
  late final _library = TextEditingController(text: _s.library);
  late final _proxy = TextEditingController(text: _s.proxy);
  late final _appId = TextEditingController(text: _s.translateAppId);
  late final _key = TextEditingController(text: _s.translateKey);
  late final _model = TextEditingController(text: _s.translateModel);
  late final _url = TextEditingController(text: _s.translateUrl);
  bool _saving = false;

  /// 刮削站点（导入工具给的默认地址）。null 表示还没读到。
  List<ScraperSite>? _sites;
  String? _sitesError;
  final _siteUrls = <String, TextEditingController>{};
  late final _siteOn = <String, bool>{
    for (final e in _s.sites.entries) e.key: e.value.enabled,
  };

  @override
  void initState() {
    super.initState();
    _loadSites();
  }

  /// 站点列表从导入工具取（默认地址只在 backend/javsp/config.py 的 SITE_URLS 写一份）。
  Future<void> _loadSites() async {
    try {
      final sites = await widget.services.imports.sites();
      if (!mounted) return;
      setState(() {
        _sites = sites;
        for (final site in sites) {
          _siteUrls[site.id] = TextEditingController(
            text: _s.sites[site.id]?.url ?? '',
          );
        }
      });
    } catch (e) {
      if (mounted) setState(() => _sitesError = '$e');
    }
  }

  /// 站点设置：列表没读到时原样保留以前存的。
  Map<String, SiteSetting> _collectSites() {
    if (_sites == null) return _s.sites;
    return {
      for (final site in _sites!)
        if (!SiteSetting(
          url: _siteUrls[site.id]!.text,
          enabled: _siteOn[site.id] ?? true,
        ).isDefault)
          site.id: SiteSetting(
            url: _siteUrls[site.id]!.text.trim(),
            enabled: _siteOn[site.id] ?? true,
          ),
    };
  }

  @override
  void dispose() {
    for (final c in [
      _incoming,
      _library,
      _proxy,
      _appId,
      _key,
      _model,
      _url,
      ..._siteUrls.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(TextEditingController c) async {
    final dir = await getDirectoryPath(
      initialDirectory: c.text.isEmpty ? null : c.text,
    );
    if (dir != null) setState(() => c.text = dir);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final s = _s.copyWith(
      incoming: _incoming.text,
      library: _library.text,
      proxy: normalizeProxy(_proxy.text),
      translateAppId: _appId.text,
      translateKey: _key.text,
      translateModel: _model.text,
      translateUrl: _url.text,
      sites: _collectSites(),
    );
    final link = widget.services.imports;
    await link.saveSettings(s);
    if (!mounted) return;
    setState(() {
      _s = s;
      _proxy.text = s.proxy;
      _saving = false;
    });
    final st = link.status.value;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          st != null
              ? '已保存。下载文件夹里有 ${st.pending} 部可导入'
              : '已保存。${link.problem.value ?? ''}',
        ),
      ),
    );
  }

  Widget _siteRow(ScraperSite site) {
    final on = _siteOn[site.id] ?? true;
    final c = _siteUrls[site.id]!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Switch(
            value: on,
            onChanged: (v) => setState(() => _siteOn[site.id] = v),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: c,
              enabled: on,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: site.groupLabel.isEmpty
                    ? site.name
                    : '${site.name}（${site.groupLabel}）',
                hintText: site.defaultUrl,
                isDense: true,
              ),
            ),
          ),
          IconButton(
            tooltip: '恢复默认',
            icon: const Icon(Icons.restart_alt),
            onPressed: c.text.isEmpty && on
                ? null
                : () => setState(() {
                    c.clear();
                    _siteOn[site.id] = true;
                  }),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    Widget heading(String text, [String? note]) => Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: Theme.of(context).textTheme.titleLarge),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(
              note,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: t.muted),
            ),
          ],
        ],
      ),
    );
    Widget folder(String label, String hint, TextEditingController c) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: c,
                  decoration: InputDecoration(labelText: label, hintText: hint),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _pick(c),
                child: const Text('选择…'),
              ),
            ],
          ),
        );
    Widget field(
      String label,
      TextEditingController c, {
      String? hint,
      bool secret = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        obscureText: secret,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
    final engine = _s.translateEngine;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SubpageBar(title: '导入与刮削'),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(pad, 0, pad, 32),
                    children: [
                      heading(
                        '文件夹',
                        '两个文件夹要在 NAS 的同一个共享里（比如都在 Z: 盘下），导入时移动才是一瞬间。',
                      ),
                      folder('下载文件夹', r'比如 Z:\临时，迅雷下载到这里', _incoming),
                      folder('片库文件夹', r'比如 Z:\视频，Emby「视频」媒体库的位置', _library),
                      heading('刮削', '导入时自动从网站获取标题、演员、封面和字幕。'),
                      field(
                        '代理',
                        _proxy,
                        hint: '比如 127.0.0.1:7897，不用写 http://；不填就直接连网站',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('下载中文字幕'),
                        subtitle: const Text('已带中文字幕的版本和多段片不下载'),
                        value: _s.subtitles,
                        onChanged: (v) =>
                            setState(() => _s = _s.copyWith(subtitles: v)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('优先下载高清封面'),
                        subtitle: const Text('高清封面每张 8～10 MB，网络慢时可以关掉'),
                        value: _s.highresCover,
                        onChanged: (v) =>
                            setState(() => _s = _s.copyWith(highresCover: v)),
                      ),
                      heading('翻译', '把标题和简介翻译成中文。不翻译时保留日文原文。'),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (id, label) in _engines)
                            Pill(
                              label: label,
                              selected: engine == id,
                              onTap: () => setState(
                                () => _s = _s.copyWith(translateEngine: id),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (engine == 'baidu') ...[
                        field('APP ID', _appId),
                        field('密钥', _key, secret: true),
                      ],
                      if (engine == 'bing') field('密钥', _key, secret: true),
                      if (engine == 'claude') ...[
                        field('API Key', _key, secret: true),
                        field('模型（可不填）', _model, hint: 'claude-haiku-4-5'),
                      ],
                      if (engine == 'openai') ...[
                        field(
                          '接口地址',
                          _url,
                          hint: 'https://…/v1/chat/completions',
                        ),
                        field('API Key', _key, secret: true),
                        field('模型', _model),
                      ],
                      if (engine == 'google')
                        Text(
                          'Google 翻译不用填密钥。',
                          style: TextStyle(fontSize: 12.5, color: t.muted),
                        ),
                      heading(
                        '站点地址',
                        '刮削网站换了域名时在这里改，不用等发新版；空着就用默认地址。'
                            '一直连不上的站点（比如要日本 IP 的）可以关掉，刮削快一些。',
                      ),
                      if (_sites == null)
                        Text(
                          _sitesError == null
                              ? '正在读取站点列表…'
                              : '读不到站点列表：$_sitesError',
                          style: TextStyle(fontSize: 12.5, color: t.muted),
                        )
                      else
                        for (final site in _sites!) _siteRow(site),
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving ? '保存中…' : '保存'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
