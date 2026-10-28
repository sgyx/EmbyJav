import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../emby/emby_client.dart';
import 'work.dart';

/// 想要清单和演员订阅（P5）。
///
/// **存在 Emby 里**（当前用户的 DisplayPreferences，见 [EmbyClient.customPrefs]）：用户 2026-10-28 定不要常驻的后台程序，
/// 而想要清单要在手机、Mac、Windows 上都看得到。Emby 是大家都连着的那一台，存一小段 JSON 正合适，也天然按 Emby 用户分开
/// （方案第 187 条）。检查新片要用代理和抓取，只在 Windows 版里做（导入工具 `releases`）；结果写回这里，别的设备也能看到。
class WantsData {
  WantsData({List<WantItem>? items, List<Subscription>? subs})
    : items = items ?? [],
      subs = subs ?? [];

  factory WantsData.fromJson(Map<String, dynamic> j) => WantsData(
    items: [
      for (final i in (j['items'] as List? ?? const []))
        WantItem.fromJson((i as Map).cast<String, dynamic>()),
    ],
    subs: [
      for (final s in (j['subs'] as List? ?? const []))
        Subscription.fromJson((s as Map).cast<String, dynamic>()),
    ],
  );

  final List<WantItem> items;
  final List<Subscription> subs;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'items': [for (final i in items) i.toJson()],
    'subs': [for (final s in subs) s.toJson()],
  };

  WantItem? byCode(String code) {
    final key = codeKey(code);
    return items.where((i) => codeKey(i.code) == key).firstOrNull;
  }

  Subscription? sub(String name) =>
      subs.where((s) => s.name == name).firstOrNull;

  List<WantItem> withStatus(WantStatus s) =>
      items.where((i) => i.status == s).toList()
        ..sort((a, b) => b.added.compareTo(a.added));

  /// 红点：检查新片加进来、还没在「想要」页看过的。
  int get unseen =>
      items.where((i) => i.status == WantStatus.want && !i.seen).length;
}

enum WantStatus {
  want('想要'),
  have('已入库'),
  dismissed('不要了');

  const WantStatus(this.label);
  final String label;
}

class WantItem {
  WantItem({
    required this.code,
    this.title = '',
    this.actors = const [],
    this.date = '',
    this.cover = '',
    this.url = '',
    this.source = '',
    required this.added,
    this.status = WantStatus.want,
    this.seen = false,
    this.changed,
    this.compilation = false,
  });

  factory WantItem.fromJson(Map<String, dynamic> j) => WantItem(
    code: j['code'] as String,
    title: j['title'] as String? ?? '',
    actors: [for (final a in (j['actors'] as List? ?? const [])) '$a'],
    date: j['date'] as String? ?? '',
    cover: j['cover'] as String? ?? '',
    url: j['url'] as String? ?? '',
    source: j['source'] as String? ?? '',
    added: DateTime.tryParse(j['added'] as String? ?? '') ?? DateTime(2000),
    status: WantStatus.values.asNameMap()[j['status']] ?? WantStatus.want,
    seen: j['seen'] == true,
    changed: DateTime.tryParse(j['changed'] as String? ?? ''),
    compilation: j['compilation'] == true,
  );

  final String code;
  final String title;
  final List<String> actors;

  /// 发行日期 `2026-10-09`，不知道时为空。
  final String date;
  final String cover;

  /// 作品在来源网站上的页面。
  final String url;

  /// 怎么来的：订阅的演员名；手动加的为空。
  final String source;
  final DateTime added;
  WantStatus status;
  bool seen;

  /// 最近一次改状态（入库、不要了）的时间，清理旧记录用。
  DateTime? changed;
  final bool compilation;

  Map<String, dynamic> toJson() => {
    'code': code,
    if (title.isNotEmpty) 'title': title,
    if (actors.isNotEmpty) 'actors': actors,
    if (date.isNotEmpty) 'date': date,
    if (cover.isNotEmpty) 'cover': cover,
    if (url.isNotEmpty) 'url': url,
    if (source.isNotEmpty) 'source': source,
    'added': added.toIso8601String(),
    'status': status.name,
    if (seen) 'seen': true,
    if (changed != null) 'changed': changed!.toIso8601String(),
    if (compilation) 'compilation': true,
  };
}

/// 订阅的演员。
class Subscription {
  Subscription({
    required this.name,
    required this.since,
    this.sourceId = '',
    this.lastChecked,
    this.lastError = '',
    this.note = '',
  });

  factory Subscription.fromJson(Map<String, dynamic> j) => Subscription(
    name: j['name'] as String,
    since: j['since'] as String? ?? '',
    sourceId: j['source_id'] as String? ?? '',
    lastChecked: DateTime.tryParse(j['checked'] as String? ?? ''),
    lastError: j['error'] as String? ?? '',
    note: j['note'] as String? ?? '',
  );

  /// Emby 里的演员名。
  final String name;

  /// 发行日期在这天及以后的新片自动进想要（`2026-08-29`）。订阅时定为订阅前 [Subscription.lookBack]，
  /// 不然第一次检查会把这位演员几百部旧片全塞进想要清单。
  final String since;

  /// 来源网站上这位演员的编号。第一次检查时按名字找到后记下，以后不用再搜。
  String sourceId;
  DateTime? lastChecked;

  /// 上次检查出的问题（找不到这位演员、网站打不开…），给页面显示。
  String lastError;

  /// 上次检查的备注（比如「按名字没有完全对上，用的是唯一的搜索结果」）。
  String note;

  /// 订阅时往回看多少天：最近两个月的新片也算。
  static const lookBack = Duration(days: 60);

  Map<String, dynamic> toJson() => {
    'name': name,
    'since': since,
    if (sourceId.isNotEmpty) 'source_id': sourceId,
    if (lastChecked != null) 'checked': lastChecked!.toIso8601String(),
    if (lastError.isNotEmpty) 'error': lastError,
    if (note.isNotEmpty) 'note': note,
  };
}

/// 检查新片得到的一部作品（导入工具 `releases` 的输出）。
class Release {
  Release({
    required this.code,
    this.title = '',
    this.date = '',
    this.cover = '',
    this.url = '',
    this.compilation = false,
  });

  factory Release.fromJson(Map<String, dynamic> j) => Release(
    code: j['code'] as String,
    title: j['title'] as String? ?? '',
    date: j['date'] as String? ?? '',
    cover: j['cover'] as String? ?? '',
    url: j['url'] as String? ?? '',
    compilation: j['compilation'] == true,
  );

  final String code;
  final String title;
  final String date;
  final String cover;
  final String url;

  /// 合集、精选集（标题里有「ベスト」「総集編」之类）。不自动进想要，演员页的库外作品里照样能看到、能手动加。
  final bool compilation;
}

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 想要清单的规则，不碰网络，单测直接测。
class WantsRules {
  /// 已入库、不要了的记录留这么久。留着是为了检查新片时不再加回来；入库的过期后也不会被加回来，因为库里有了。
  static const keepHave = Duration(days: 90);

  /// 库里已经有的标为已入库。导入后、读完片库、打开想要页时都对一遍。返回标了几部。
  static int reconcile(WantsData d, Set<String> libraryKeys, {DateTime? now}) {
    final t = now ?? DateTime.now();
    var n = 0;
    for (final i in d.items) {
      if (i.status == WantStatus.want &&
          libraryKeys.contains(codeKey(i.code))) {
        i
          ..status = WantStatus.have
          ..changed = t;
        n++;
      }
    }
    d.items.removeWhere(
      (i) =>
          i.status == WantStatus.have &&
          i.changed != null &&
          t.difference(i.changed!) > keepHave,
    );
    return n;
  }

  /// 把一位订阅演员的检查结果并进清单，返回新加的几部。
  /// 不加：库里有的、清单里已经有的（包括「不要了」）、合集、发行日期早于订阅起点的。
  static int mergeReleases(
    WantsData d,
    String actor,
    List<Release> releases,
    Set<String> libraryKeys, {
    DateTime? now,
  }) {
    final sub = d.sub(actor);
    final since = sub?.since ?? '';
    var n = 0;
    for (final r in releases) {
      if (r.compilation) continue;
      if (libraryKeys.contains(codeKey(r.code))) continue;
      if (d.byCode(r.code) != null) continue;
      // 日期是 yyyy-mm-dd，字符串比较就是日期比较；不知道日期的也加（宁可多提醒）
      if (since.isNotEmpty &&
          r.date.isNotEmpty &&
          r.date.compareTo(since) < 0) {
        continue;
      }
      d.items.add(
        WantItem(
          code: r.code,
          title: r.title,
          actors: [actor],
          date: r.date,
          cover: r.cover,
          url: r.url,
          source: actor,
          added: now ?? DateTime.now(),
        ),
      );
      n++;
    }
    return n;
  }

  /// 手动加（演员页的库外作品、想要页手动输入番号）。已经在清单里的改回「想要」。
  static WantItem addManual(
    WantsData d, {
    required String code,
    String title = '',
    List<String> actors = const [],
    String date = '',
    String cover = '',
    String url = '',
    DateTime? now,
  }) {
    final existing = d.byCode(code);
    if (existing != null) {
      existing
        ..status = WantStatus.want
        ..seen = true
        ..changed = now ?? DateTime.now();
      return existing;
    }
    final item = WantItem(
      code: code.trim().toUpperCase(),
      title: title,
      actors: actors,
      date: date,
      cover: cover,
      url: url,
      added: now ?? DateTime.now(),
      seen: true,
    );
    d.items.add(item);
    return item;
  }

  static void subscribe(WantsData d, String name, {DateTime? now}) {
    if (d.sub(name) != null) return;
    final t = now ?? DateTime.now();
    d.subs.add(
      Subscription(name: name, since: _day(t.subtract(Subscription.lookBack))),
    );
  }

  static void unsubscribe(WantsData d, String name) =>
      d.subs.removeWhere((s) => s.name == name);
}

/// 读写 Emby 里的那份数据，并给侧栏红点一个可监听的数。
/// 每次改都是「读最新的 → 改 → 写回」，两台设备先后改不会互相覆盖掉对方刚加的东西（同时改的极端情况以后写的为准）。
class WantsStore {
  WantsStore(this.client);

  final EmbyClient client;

  static const prefsId = 'embyjav-wants';
  static const _key = 'data';

  /// 最近一次读到的数据；还没读过时为 null。
  final data = ValueNotifier<WantsData?>(null);

  /// 读失败的原因（比如账号没有权限、Emby 版本不支持），给页面显示。
  final error = ValueNotifier<String?>(null);

  Future<WantsData> load() async {
    try {
      final prefs = await client.customPrefs(prefsId);
      final raw = prefs[_key];
      final d = raw == null || raw.isEmpty
          ? WantsData()
          : WantsData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      data.value = d;
      error.value = null;
      return d;
    } catch (e) {
      error.value = '读不到想要清单：$e';
      rethrow;
    }
  }

  /// 读最新的、改、写回。[change] 返回 false 表示没改动，不写。
  Future<WantsData> update(bool Function(WantsData d) change) async {
    final d = await load();
    if (!change(d)) return d;
    await client.saveCustomPrefs(prefsId, {_key: jsonEncode(d.toJson())});
    // 赋一个新对象，监听的人才会收到通知
    data.value = WantsData.fromJson(d.toJson());
    return data.value!;
  }

  /// 库里有的标为已入库（打开想要页、导入完、读完片库时调）。
  Future<void> reconcile(Set<String> libraryKeys) async {
    await update((d) {
      final before = jsonEncode(d.toJson());
      WantsRules.reconcile(d, libraryKeys);
      return jsonEncode(d.toJson()) != before;
    });
  }

  /// 打开想要页时把红点清掉。
  Future<void> markAllSeen() => update((d) {
    var changed = false;
    for (final i in d.items) {
      if (!i.seen) {
        i.seen = true;
        changed = true;
      }
    }
    return changed;
  });
}
