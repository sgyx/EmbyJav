import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../backend/import_settings.dart';
import '../library/wants.dart';
import '../library/web_image.dart';
import '../platform.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'import_link.dart';
import 'theme.dart';
import 'widgets.dart';

/// 检查订阅演员的新片：导入工具查 → 并进 Emby 里的想要清单。只在 Windows 版里能做（要用那里的代理和抓取）。
/// 返回给用户看的一句话总结。
Future<String> checkNewReleases(
  AppServices s, {
  void Function(String step)? onProgress,
}) async {
  final tool = await s.imports.ready();
  final current = await s.wants.load();
  if (current.subs.isEmpty) return '还没有订阅演员：在演员页点「订阅新片」';
  final result = await tool.releases([
    for (final sub in current.subs)
      {
        'name': sub.name,
        'source_id': sub.sourceId,
        'since': sub.since,
        'codes': s.repo.codesOf(sub.name),
      },
  ], onProgress: onProgress);
  final keys = s.repo.codeKeys();
  var added = 0;
  final problems = <String>[];
  await s.wants.update((d) {
    final now = DateTime.now();
    for (final a in result.actors) {
      final sub = d.sub(a.name);
      if (sub == null) continue; // 检查期间在别的设备上取消了订阅
      sub
        ..lastChecked = now
        ..lastError = a.error
        ..note = a.note;
      if (a.sourceId.isNotEmpty) sub.sourceId = a.sourceId;
      if (a.error.isEmpty) {
        added += WantsRules.mergeReleases(
          d,
          a.name,
          a.releases,
          keys,
          now: now,
        );
      } else {
        problems.add('${a.name}：${a.error}');
      }
    }
    WantsRules.reconcile(d, keys, now: now);
    return true;
  });
  return ['查了 ${result.actors.length} 位演员，新加 $added 部', ...problems].join('\n');
}

/// 打开 Windows 版时自动查一次新片，查到的亮红点（不在想要页里，所以不算看过）。
/// 方案里的「订阅演员，有新片时提醒」：用户不一定记得去点「检查新片」。
/// 距上次检查不到 [autoCheckEvery] 就不查，免得每次打开都去请求别人的网站；出错不打扰，问题记在订阅上，想要页里能看到。
const autoCheckEvery = Duration(hours: 12);

Future<void> autoCheckNewReleases(AppServices s) async {
  if (!canCheckReleases || s.imports.tool.value == null) return;
  if (!s.imports.settings.value.ready) return;
  try {
    final d = await s.wants.load();
    if (d.subs.isEmpty) return;
    final last = d.subs
        .map((x) => x.lastChecked)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (last != null && DateTime.now().difference(last) < autoCheckEvery) {
      return;
    }
    await checkNewReleases(s);
  } catch (_) {
    // 自动检查失败不弹提示：网络不好时每次打开都报错太烦，手动点「检查新片」能看到原因
  }
}

/// 演员页「库外作品」：查这位演员在来源网站上的全部作品，列出库里没有的，可以一部部加进想要。
/// 和订阅无关，没订阅的演员也能看。只在 Windows 版里有。
Future<void> showActorReleases(
  BuildContext context,
  AppServices s,
  String name,
) => showDialog<void>(
  context: context,
  builder: (_) => _ActorReleasesDialog(services: s, name: name),
);

class _ActorReleasesDialog extends StatefulWidget {
  const _ActorReleasesDialog({required this.services, required this.name});

  final AppServices services;
  final String name;

  @override
  State<_ActorReleasesDialog> createState() => _ActorReleasesDialogState();
}

class _ActorReleasesDialogState extends State<_ActorReleasesDialog> {
  List<Release>? _releases;
  String? _error;
  final _added = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = widget.services;
      final tool = await s.imports.ready();
      final wants = await s.wants.load();
      final result = await tool.releases([
        {
          'name': widget.name,
          'source_id': wants.sub(widget.name)?.sourceId ?? '',
          'since': '',
          'codes': s.repo.codesOf(widget.name),
        },
      ]);
      final a = result.actors.single;
      if (a.error.isNotEmpty) throw StateError(a.error);
      final keys = s.repo.codeKeys();
      if (mounted) {
        setState(() {
          _releases = [
            for (final r in a.releases)
              if (!keys.contains(codeKey(r.code))) r,
          ];
          for (final r in _releases!) {
            if (wants.byCode(r.code)?.status == WantStatus.want) {
              _added.add(r.code);
            }
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _add(Release r) async {
    setState(() => _added.add(r.code));
    try {
      await widget.services.wants.update((d) {
        WantsRules.addManual(
          d,
          code: r.code,
          title: r.title,
          actors: [widget.name],
          date: r.date,
          cover: r.cover,
          url: r.url,
        );
        return true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _added.remove(r.code);
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final list = _releases;
    return AlertDialog(
      title: Text('${widget.name} 的库外作品'),
      content: SizedBox(
        width: 520,
        height: 480,
        child: _error != null
            ? Text(_error!, style: TextStyle(color: t.ink))
            : list == null
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
            ? const EmptyHint(icon: Icons.check, text: '来源网站上的作品库里都有了')
            : ListView(
                children: [
                  for (final r in list)
                    WantRow(
                      code: r.code,
                      title: r.title,
                      meta: [
                        if (r.date.isNotEmpty) r.date,
                        if (r.compilation) '合集 / 特典',
                      ].join(' · '),
                      cover: r.cover,
                      proxy: widget.services.imports.settings.value.proxy,
                      onOpen: () => openWorkWeb(
                        context,
                        workWebLinks(
                          r.code,
                          r.url,
                          widget.services.imports.settings.value,
                        ).first.$2,
                      ),
                      trailing: _added.contains(r.code)
                          ? Text(
                              '已在想要',
                              style: TextStyle(fontSize: 12, color: t.muted),
                            )
                          : TextButton(
                              onPressed: () => _add(r),
                              child: const Text('加入想要'),
                            ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 想要清单、库外作品共用的一行：小封面、番号（点一下复制）、标题、日期等、右侧操作。
class WantRow extends StatelessWidget {
  const WantRow({
    super.key,
    required this.code,
    required this.title,
    required this.meta,
    required this.cover,
    required this.proxy,
    this.trailing,
    this.dimmed = false,
    this.onOpen,
  });

  final String code;
  final String title;
  final String meta;
  final String cover;
  final String proxy;
  final Widget? trailing;
  final bool dimmed;

  /// 点封面、标题时打开网页（用户 2026-10-28 要的）；点番号还是复制。
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final placeholder = ColoredBox(
      color: t.sunk,
      child: Center(
        child: Text(
          code,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: t.muted),
        ),
      ),
    );
    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: onOpen,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusBadge),
                child: SizedBox(
                  width: 60,
                  height: 80,
                  child: cover.isEmpty
                      ? placeholder
                      : Image(
                          image: WebImageProvider(cover, proxy),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.maybeOf(context)
                          ?.showSnackBar(SnackBar(content: Text('已复制 $code')));
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            code,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: t.ink,
                              fontWeight: FontWeight.w600,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.copy, size: 13, color: t.muted),
                      ],
                    ),
                  ),
                  if (title.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    InkWell(
                      onTap: onOpen,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: title),
                            if (onOpen != null)
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Icon(
                                    Icons.open_in_new,
                                    size: 12,
                                    color: t.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: t.ink2),
                      ),
                    ),
                  ],
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: t.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    );
  }
}

/// 一部片能打开的网页：来源网站的详情页（检查新片时给的 r18.dev / jav321 地址），再加 JavDB、JavBus 的搜索。
/// 手动加的番号没有详情页，只有搜索。JavDB、JavBus 的地址用设置里改过的（和刮削共用「站点地址」）。
List<(String, String)> workWebLinks(
  String code,
  String detailUrl,
  ImportSettings settings,
) {
  String base(String id, String fallback) {
    final custom = settings.sites[id]?.url.trim() ?? '';
    if (custom.isEmpty) return fallback;
    final u = custom.contains('://') ? custom : 'https://$custom';
    return u.endsWith('/') ? u.substring(0, u.length - 1) : u;
  }

  final q = Uri.encodeComponent(code);
  return [
    if (detailUrl.isNotEmpty)
      ('打开详情页（${Uri.tryParse(detailUrl)?.host ?? '来源网站'}）', detailUrl),
    ('在 JavDB 搜索', '${base('javdb', 'https://javdb.com')}/search?q=$q&f=all'),
    ('在 JavBus 搜索', '${base('javbus', 'https://www.javbus.com')}/search/$q'),
  ];
}

/// 用浏览器打开；打不开时提示，省得用户以为没点上。
Future<void> openWorkWeb(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!await AppPlatform.openWeb(url)) {
    messenger?.showSnackBar(SnackBar(content: Text('打不开浏览器：$url')));
  }
}

/// 检查新片只在 Windows 版里有。
bool get canCheckReleases => ImportLink.supported;
