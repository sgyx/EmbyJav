import '../emby/emby_client.dart';
import '../emby/models.dart';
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

  Future<void> load() async {
    final items = await client.allWorks(libraryId);
    works = groupWorks(items);
    _byItemId
      ..clear()
      ..addEntries([
        for (final w in works)
          for (final v in w.versions) MapEntry(v.item.id, w),
      ]);
    loadedAt = DateTime.now();
  }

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

  /// 常看演员：按观看次数，其次按作品数。
  List<ActorStat> topActors({int limit = 12}) {
    final stats = <String, ActorStat>{};
    for (final w in works) {
      for (final person in w.cast) {
        final s = stats.putIfAbsent(person.name, () => ActorStat(person));
        s.works++;
        s.plays += w.playCount;
        if (w.watched) s.watched++;
      }
    }
    final list = stats.values.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.works.compareTo(a.works);
      });
    return list.take(limit).toList();
  }

  List<Work> query(WorkQuery q) {
    final result = works.where((w) {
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
    this.text = '',
    this.sort = WorkSort.dateAdded,
    this.descending = true,
  });

  final Set<WorkFlag> flags;
  final String? actor;
  final String? studio;
  final int? year;
  final String text;
  final WorkSort sort;
  final bool descending;

  WorkQuery copyWith({
    Set<WorkFlag>? flags,
    String? Function()? actor,
    String? Function()? studio,
    int? Function()? year,
    String? text,
    WorkSort? sort,
    bool? descending,
  }) => WorkQuery(
    flags: flags ?? this.flags,
    actor: actor != null ? actor() : this.actor,
    studio: studio != null ? studio() : this.studio,
    year: year != null ? year() : this.year,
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

  final EmbyPerson person;
  int works = 0;
  int watched = 0;
  int plays = 0;
}
