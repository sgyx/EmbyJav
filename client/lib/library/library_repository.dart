import '../emby/emby_client.dart';
import '../emby/models.dart';
import 'tag_map.dart';
import 'work.dart';

/// 片库：一次读完媒体库里的全部作品（两千部左右），筛选、排序、搜索都在本地做。
///
/// 同番号的多个版本按 Emby 外部 ID `num` 合并成一部作品。
class LibraryRepository {
  LibraryRepository(this.client, this.libraryId);

  final EmbyClient client;
  final String libraryId;

  List<Work> works = const [];
  final _byItemId = <String, Work>{};
  DateTime? loadedAt;

  /// 是否用整理后的标签（tag_map.dart）。用户在设置里核对过映射表才打开。
  bool get useUnifiedTags => _useUnifiedTags;
  bool _useUnifiedTags = false;
  set useUnifiedTags(bool v) {
    _useUnifiedTags = v;
    _tagCache.clear();
  }

  final _tagCache = <String, List<String>>{};
  List<ActorStat>? _actorStats;

  Future<void> load() async {
    final items = await client.allWorks(libraryId);
    works = groupWorks(items);
    _byItemId
      ..clear()
      ..addEntries([
        for (final w in works)
          for (final v in w.versions) MapEntry(v.item.id, w),
      ]);
    _tagCache.clear();
    _actorStats = null;
    _seriesLoad = null;
    _seriesLoaded = false;
    _series = const [];
    _seriesByWork.clear();
    _generation++;
    loadedAt = DateTime.now();
  }

  /// 作品的标签：打开整理时是统一后的，否则是 Emby 里的原样。
  List<String> tagsOf(Work w) => _useUnifiedTags
      ? _tagCache.putIfAbsent(w.key, () => unifyTags(w.tags))
      : w.tags;

  Work? byItemId(String id) => _byItemId[id];

  /// 继续观看：Emby 的「看到一半」列表。多段片的分段归到所属作品，同一作品只出现一次。
  Future<List<ResumeEntry>> resume() async {
    final items = await client.resumeItems(libraryId);
    final seen = <String>{};
    final entries = <ResumeEntry>[];
    for (final item in items) {
      final work = byItemId(item.seriesId ?? item.id) ?? byItemId(item.id);
      if (work == null || !seen.add(work.key)) continue;
      entries.add(ResumeEntry(work, item));
    }
    return entries;
  }

  List<Work> recentlyAdded({int limit = 18, bool? vr}) => query(
    WorkQuery(sort: WorkSort.dateAdded, flags: {if (vr == true) WorkFlag.vr}),
  ).where((w) => vr != false || !w.isVr).take(limit).toList();

  /// 这位演员在库里的几部片的番号，最近入库的在前。检查新片时来源网站按它认人（同名、改名都靠它分清）。
  List<String> codesOf(String actor, {int limit = 3}) {
    final list = works.where((w) => w.actors.contains(actor)).toList()
      ..sort(
        (a, b) =>
            (b.dateAdded ?? DateTime(0)).compareTo(a.dateAdded ?? DateTime(0)),
      );
    return [for (final w in list.take(limit)) w.code];
  }

  /// 库里所有作品的番号（规范化后），想要清单对账用。
  Set<String> codeKeys() => {for (final w in works) codeKey(w.code)};

  /// 常看演员：按观看次数，其次按作品数。
  List<ActorStat> topActors({int limit = 12}) {
    final list = [...actorStats()]
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.works.compareTo(a.works);
      });
    return list.take(limit).toList();
  }

  /// 全部演员的统计，按作品数从多到少。头像取任意一部作品里带头像的那条记录。
  List<ActorStat> actorStats() => _actorStats ??= () {
    final stats = <String, ActorStat>{};
    for (final w in works) {
      for (final person in w.cast) {
        final s = stats.putIfAbsent(person.name, () => ActorStat(person));
        if (s.person.imageTag == null && person.imageTag != null) {
          s.person = person;
        }
        s.works++;
        s.plays += w.playCount;
        if (w.watched) s.watched++;
        if (w.isVr) s.vr++;
        final added = w.dateAdded;
        if (added != null &&
            (s.lastAdded == null || added.isAfter(s.lastAdded!))) {
          s.lastAdded = added;
        }
      }
    }
    return stats.values.toList()..sort((a, b) => b.works.compareTo(a.works));
  }();

  ActorStat? actor(String name) =>
      actorStats().where((a) => a.person.name == name).firstOrNull;

  /// 常合作演员：和这位演员同时出现次数最多的人。
  List<(ActorStat, int)> coActors(String name, {int limit = 12}) {
    final counts = <String, int>{};
    for (final w in works) {
      if (!w.actors.contains(name)) continue;
      for (final other in w.actors) {
        if (other != name) counts[other] = (counts[other] ?? 0) + 1;
      }
    }
    final byName = {for (final a in actorStats()) a.person.name: a};
    final list = [
      for (final e in counts.entries)
        if (byName[e.key] != null) (byName[e.key]!, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return list.take(limit).toList();
  }

  /// 厂牌：每个厂牌的作品，新入库的在前。按作品数从多到少。
  List<WorkGroup> studioGroups() {
    final groups = <String, List<Work>>{};
    for (final w in works) {
      for (final s in w.studios) {
        groups.putIfAbsent(s, () => []).add(w);
      }
    }
    return [for (final e in groups.entries) WorkGroup(e.key, _byAdded(e.value))]
      ..sort((a, b) => b.works.length.compareTo(a.works.length));
  }

  // ---- 系列：Emby 合集（JavSP 把 NFO 的 <set> 写成合集） ----

  Future<void>? _seriesLoad;
  List<SeriesInfo> _series = const [];
  final _seriesByWork = <String, List<SeriesInfo>>{};

  /// 已经读到的系列，只含本媒体库里有作品的合集，按作品数从多到少。
  List<SeriesInfo> get series => _series;
  bool get seriesLoaded => _seriesLoaded;
  bool _seriesLoaded = false;

  /// 每次重新读片库加一；读系列读到一半片库被重读时，丢掉旧结果。
  int _generation = 0;

  List<SeriesInfo> seriesOf(Work w) => _seriesByWork[w.key] ?? const [];

  /// 合集不能按媒体库筛，也没法从作品反查所属合集，只能逐个读成员。
  /// 一百多个合集，6 个并发；读完缓存到下次重新读片库。失败了下次调用会重试。
  Future<void> loadSeries() =>
      _seriesLoad ??= _loadSeries().catchError((Object e) {
        _seriesLoad = null;
        throw e;
      });

  Future<void> _loadSeries() async {
    final generation = _generation;
    final sets = await client.collections();
    final result = <SeriesInfo>[];
    var next = 0;
    Future<void> worker() async {
      while (next < sets.length) {
        final set = sets[next++];
        final ids = await client.collectionItemIds(set.id);
        final members = <String, Work>{};
        for (final id in ids) {
          final w = byItemId(id);
          if (w != null) members[w.key] = w;
        }
        if (members.isNotEmpty) {
          result.add(SeriesInfo(set, _byAdded(members.values.toList())));
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    if (generation != _generation) return;
    result.sort((a, b) => b.works.length.compareTo(a.works.length));
    _seriesByWork.clear();
    for (final s in result) {
      for (final w in s.works) {
        _seriesByWork.putIfAbsent(w.key, () => []).add(s);
      }
    }
    _series = result;
    _seriesLoaded = true;
  }

  static List<Work> _byAdded(List<Work> list) =>
      list..sort((a, b) => _cmpDate(b.dateAdded, a.dateAdded));

  /// 筛选和排序；[from] 给了就只在这些作品里筛（演员、厂牌、系列页用）。
  List<Work> query(WorkQuery q, {Iterable<Work>? from}) {
    final result = (from ?? works).where((w) {
      for (final flag in q.flags) {
        final ok = switch (flag) {
          WorkFlag.unwatched => !w.watched,
          WorkFlag.inProgress => w.inProgress,
          WorkFlag.chineseSub => w.hasChineseSub,
          WorkFlag.fourK => w.is4K,
          WorkFlag.vr => w.isVr,
          WorkFlag.multiPart => w.isMultiPart,
        };
        if (!ok) return false;
      }
      if (q.actor != null && !w.actors.contains(q.actor)) return false;
      if (q.studio != null && !w.studios.contains(q.studio)) return false;
      if (q.year != null && w.year != q.year) return false;
      if (q.tag != null && !tagsOf(w).contains(q.tag)) return false;
      return w.matches(q.text);
    }).toList();

    int compare(Work a, Work b) => switch (q.sort) {
      WorkSort.dateAdded => _cmpDate(a.dateAdded, b.dateAdded),
      WorkSort.releaseDate => _cmpDate(a.releaseDate, b.releaseDate),
      WorkSort.code => b.code.compareTo(a.code),
      WorkSort.runTime => a.runTime.compareTo(b.runTime),
    };
    result.sort((a, b) => q.descending ? -compare(a, b) : compare(a, b));
    return result;
  }

  static int _cmpDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    return a.compareTo(b);
  }

  /// 筛选下拉框的候选：按作品数从多到少。
  List<(String, int)> actorOptions() => _count((w) => w.actors);
  List<(String, int)> studioOptions() => _count((w) => w.studios);
  List<(String, int)> tagOptions() => _count(tagsOf);
  List<int> yearOptions() => ({
    for (final w in works)
      if (w.year != null) w.year!,
  }.toList()..sort()).reversed.toList();

  List<(String, int)> _count(List<String> Function(Work) pick) {
    final counts = <String, int>{};
    for (final w in works) {
      for (final name in pick(w)) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
    return (counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2)));
  }
}

enum WorkFlag {
  unwatched('未看'),
  inProgress('看到一半'),
  chineseSub('中文字幕'),
  fourK('4K'),
  vr('VR'),
  multiPart('多段');

  const WorkFlag(this.label);
  final String label;
}

enum WorkSort {
  dateAdded('入库时间'),
  releaseDate('发行日期'),
  code('番号'),
  runTime('时长');

  const WorkSort(this.label);
  final String label;
}

class WorkQuery {
  const WorkQuery({
    this.flags = const {},
    this.actor,
    this.studio,
    this.year,
    this.tag,
    this.text = '',
    this.sort = WorkSort.dateAdded,
    this.descending = true,
  });

  final Set<WorkFlag> flags;
  final String? actor;
  final String? studio;
  final int? year;
  final String? tag;
  final String text;
  final WorkSort sort;
  final bool descending;

  WorkQuery copyWith({
    Set<WorkFlag>? flags,
    String? Function()? actor,
    String? Function()? studio,
    int? Function()? year,
    String? Function()? tag,
    String? text,
    WorkSort? sort,
    bool? descending,
  }) => WorkQuery(
    flags: flags ?? this.flags,
    actor: actor != null ? actor() : this.actor,
    studio: studio != null ? studio() : this.studio,
    year: year != null ? year() : this.year,
    tag: tag != null ? tag() : this.tag,
    text: text ?? this.text,
    sort: sort ?? this.sort,
    descending: descending ?? this.descending,
  );
}

/// 继续观看的一项：作品，以及 Emby 记录的那个条目（单文件片本身，或多段片的某一段）。
class ResumeEntry {
  ResumeEntry(this.work, this.item);

  final Work work;
  final EmbyItem item;

  Duration get remaining => item.runTime - item.resumePosition;
  double get progress =>
      item.runTimeTicks == 0 ? 0 : item.positionTicks / item.runTimeTicks;
}

class ActorStat {
  ActorStat(this.person);

  EmbyPerson person;
  int works = 0;
  int watched = 0;
  int plays = 0;
  int vr = 0;
  DateTime? lastAdded;

  String get name => person.name;
}

/// 按某个字段归在一起的作品（厂牌）。
class WorkGroup {
  WorkGroup(this.name, this.works);

  final String name;

  /// 新入库的在前。
  final List<Work> works;
}

/// 一个系列（Emby 合集）及其在本媒体库里的作品。
class SeriesInfo extends WorkGroup {
  SeriesInfo(this.collection, List<Work> works) : super(collection.name, works);

  final EmbyItem collection;
}
