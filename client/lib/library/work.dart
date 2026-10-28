import '../emby/models.dart';

/// 比较、搜索用的番号：大写，`_` 和空格换成 `-`，数字部分去掉前导零。
/// `prdvr-44`、`PRDVR-044`、`PRDVR_044` 都是 `PRDVR-44`。
String codeKey(String raw) {
  final s = raw.trim().toUpperCase().replaceAll(RegExp(r'[_\s]+'), '-');
  final m = RegExp(r'^(.*[A-Z])-?0*(\d+)$').firstMatch(s);
  return m == null ? s : '${m.group(1)}-${m.group(2)}';
}

/// 在文件名里找番号：前缀和数字之间可有可无连字符，数字前可多可少零。
RegExp _codePattern(String code) {
  final key = codeKey(code);
  final m = RegExp(r'^(.*[A-Z])-(\d+)$').firstMatch(key);
  if (m == null) return RegExp(RegExp.escape(key));
  return RegExp('${RegExp.escape(m.group(1)!)}[-\\s]?0*${m.group(2)}(?!\\d)');
}

/// 搜索用：只留字母和数字（`PRDVR-44` → `PRDVR44`）。
String searchKey(String raw) =>
    codeKey(raw).replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// 同一部作品的一个版本：一个 Emby 条目（单文件片是 Movie，多段片是 Series）。
class WorkVersion {
  WorkVersion(this.item, this.code) : marks = _marks(item, code);

  final EmbyItem item;
  final String code;

  /// 版本标记，从文件夹或文件名里番号后面的后缀识别：中文字幕、无码、4K。
  final Set<VersionMark> marks;

  String get label =>
      marks.isEmpty ? '原版' : marks.map((m) => m.label).join(' ');

  static Set<VersionMark> _marks(EmbyItem item, String code) {
    final path = (item.path ?? '').replaceAll('\\', '/');
    final name = path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? '';
    final stem = name.contains('.') && !item.isMultiPart
        ? name.substring(0, name.lastIndexOf('.'))
        : name;
    final upper = stem.toUpperCase().replaceAll('_', '-');
    // 只看番号后面的部分（`ABF-007-C`、`cawd-186-4K`）。番号在名字里可能少了前导零（`PRDVR-44`）。
    final match = _codePattern(code).firstMatch(upper);
    final rest = match == null ? upper : upper.substring(match.end);
    final tokens = rest
        .split(RegExp(r'[-\s.]+'))
        .where((t) => t.isNotEmpty)
        .toSet();
    return {
      if (tokens.contains('C') || tokens.contains('CH')) VersionMark.chineseSub,
      if (tokens.contains('UC') || tokens.contains('U')) VersionMark.uncensored,
      if (tokens.contains('4K') || tokens.contains('2160P')) VersionMark.fourK,
    };
  }
}

enum VersionMark {
  chineseSub('中文字幕'),
  uncensored('无码'),
  fourK('4K');

  const VersionMark(this.label);
  final String label;
}

/// 一部作品：同一个番号的所有版本合在一起，界面上就是一张卡片。
class Work {
  Work(this.key, List<WorkVersion> versions) : versions = _ordered(versions);

  final String key;

  /// 第一个是主版本：资料最全、优先中文字幕版。卡片和详情页的信息取自它。
  final List<WorkVersion> versions;

  static List<WorkVersion> _ordered(List<WorkVersion> versions) {
    int score(WorkVersion v) =>
        (v.item.actors.isNotEmpty ? 100 : 0) +
        (v.marks.contains(VersionMark.chineseSub) ? 10 : 0) +
        (v.marks.isEmpty ? 5 : 0) +
        (v.marks.contains(VersionMark.fourK) ? 1 : 0);
    return [...versions]..sort((a, b) => score(b).compareTo(score(a)));
  }

  WorkVersion get primary => versions.first;
  EmbyItem get item => primary.item;

  String get code => primary.code.toUpperCase();
  String? get title => item.originalTitle;
  List<String> get actors => item.actors;
  List<EmbyPerson> get cast => item.cast;
  List<String> get studios => item.studios;
  List<String> get tags => {for (final v in versions) ...v.item.tags}.toList();
  DateTime? get releaseDate => item.premiereDate;

  DateTime? get dateAdded => versions
      .map((v) => v.item.dateCreated)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  DateTime? get lastPlayed => versions
      .map((v) => v.item.lastPlayed)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  int get playCount => versions.fold(0, (sum, v) => sum + v.item.playCount);
  Duration get runTime => item.runTime;

  bool get isMultiPart => versions.any((v) => v.item.isMultiPart);

  /// VR：番号前缀含 VR（DSVR、KAVR、SIVR…），或者带 VR 标签。
  bool get isVr =>
      code.split('-').first.contains('VR') ||
      tags.any((t) => t.toUpperCase() == 'VR');

  bool get hasChineseSub =>
      versions.any((v) => v.marks.contains(VersionMark.chineseSub)) ||
      tags.any(
        (t) => t.contains('中文字幕') || t.contains('内嵌字幕') || t.contains('內嵌字幕'),
      );

  bool get is4K =>
      versions.any((v) => v.marks.contains(VersionMark.fourK)) ||
      tags.contains('4K');

  bool get watched => versions.any(
    (v) => v.item.isMultiPart ? v.item.unplayedCount == 0 : v.item.played,
  );

  bool get inProgress =>
      !watched &&
      versions.any(
        (v) => v.item.isMultiPart
            ? (v.item.unplayedCount ?? 0) < (v.item.childCount ?? 0) ||
                  v.item.positionTicks > 0
            : v.item.positionTicks > 0,
      );

  /// 看到一半时的进度（0～1），卡片上的进度条用。
  double get progress {
    final i = item;
    if (i.isMultiPart) {
      final total = i.childCount ?? 0;
      return total == 0 ? 0 : (total - (i.unplayedCount ?? total)) / total;
    }
    return i.runTimeTicks == 0 ? 0 : i.positionTicks / i.runTimeTicks;
  }

  int? get year => releaseDate?.year;

  bool matches(String query) {
    final q = query.trim();
    if (q.isEmpty) return true;
    // 只有纯字母数字的输入才按番号比对；中文、日文输入（演员名、标题）不参与，
    // 否则「演员 B」会被简化成「B」，命中所有带 B 的番号。
    final key = searchKey(q);
    final looksLikeCode = RegExp(r'^[A-Za-z0-9\s_-]+$').hasMatch(q);
    if (looksLikeCode &&
        key.isNotEmpty &&
        versions.any((v) => searchKey(v.code).contains(key))) {
      return true;
    }
    final lower = q.toLowerCase();
    return actors.any((a) => a.toLowerCase().contains(lower)) ||
        (title ?? '').toLowerCase().contains(lower) ||
        studios.any((s) => s.toLowerCase().contains(lower));
  }
}

/// 把 Emby 条目按番号归并成作品。
List<Work> groupWorks(Iterable<EmbyItem> items) {
  final groups = <String, List<WorkVersion>>{};
  for (final item in items) {
    final code = item.code ?? item.name;
    groups.putIfAbsent(codeKey(code), () => []).add(WorkVersion(item, code));
  }
  return [for (final e in groups.entries) Work(e.key, e.value)];
}
