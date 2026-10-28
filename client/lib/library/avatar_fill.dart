import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../emby/emby_client.dart';
import 'gfriends.dart';
import 'library_repository.dart';

/// 补演员头像：统计 Emby 里的头像，缺的和「外链坏头像」用 Gfriends 补上（原 tools/gfriends_avatars.py，
/// 用户 2026-10-28 定「一个程序做完所有事」后搬进客户端）。
///
/// 改的是 Emby 的演员图片（存在 Emby 自己的元数据目录），不碰 NAS 上的视频和 NFO。
/// 每批先写清单再上传，能撤回最近一批。
class AvatarFill {
  AvatarFill({
    required this.emby,
    required this.gfriends,
    required this.backupDir,
  });

  final EmbyClient emby;
  final Gfriends gfriends;

  /// 清单目录（程序数据目录下的 avatar_backup）。
  final Directory backupDir;

  /// 同时检查 / 上传几位。Emby 在群晖上，太多会拖慢正在播放的人。
  static const workers = 6;

  /// 逐位看头像存在哪，再到 Gfriends 里找。[onProgress] 报「第几位 / 一共几位」。
  Future<AvatarSurvey> survey(
    List<ActorStat> stats, {
    void Function(String step, int done, int total)? onProgress,
  }) async {
    final actors = [
      for (final s in stats)
        if (s.person.id.isNotEmpty)
          AvatarActor(
            id: s.person.id,
            name: s.name,
            works: s.works,
            hasImage: s.person.imageTag != null,
          ),
    ];
    final withImage = actors.where((a) => a.hasImage).toList();
    var done = 0;
    await _pool(withImage, (a) async {
      a.imagePath = await emby.primaryImagePath(a.id) ?? '';
      final external = RegExp(r'^https?://', caseSensitive: false);
      if (!external.hasMatch(a.imagePath)) {
        a.state = AvatarState.local;
      } else {
        a.state = await emby.primaryImageWorks(a.id)
            ? AvatarState.externalOk
            : AvatarState.externalBroken;
      }
      onProgress?.call('检查头像', ++done, withImage.length);
    });
    onProgress?.call('下载 Gfriends 索引', 0, 0);
    final index = await gfriends.index();
    for (final a in actors) {
      if (a.needsFix) a.gfriends = index.match(a.name);
    }
    return AvatarSurvey(actors);
  }

  /// 下载并上传。单个失败不影响其他人；每位先记进清单再上传，中断了也能撤回。
  Future<AvatarRun> apply(
    List<AvatarActor> todo, {
    void Function(int done, int total)? onProgress,
  }) async {
    await backupDir.create(recursive: true);
    final started = DateTime.now();
    final batch = AvatarBatch(
      File(
        '${backupDir.path}${Platform.pathSeparator}batch-${started.millisecondsSinceEpoch}.json',
      ),
      started,
      [],
    );
    final run = AvatarRun();
    var done = 0;
    await _pool(todo.where((a) => a.gfriends != null).toList(), (a) async {
      try {
        final (image, type) = await gfriends.download(a.gfriends!);
        final entry = AvatarEntry(
          id: a.id,
          name: a.name,
          before: a.state,
          beforePath: a.imagePath,
          source: a.gfriends!,
        );
        batch.entries.add(entry);
        await batch.save();
        try {
          await emby.uploadPrimaryImage(a.id, image, type);
          entry.uploaded = true;
          run.done.add(a.name);
        } catch (e) {
          entry.uploaded = false;
          run.failed.add('${a.name}：$e');
        }
        await batch.save();
      } on GfriendsException catch (e) {
        run.skipped.add('${a.name}：下载失败（$e）');
      }
      onProgress?.call(++done, todo.length);
    });
    if (batch.entries.isEmpty && await batch.file.exists()) {
      await batch.file.delete();
    }
    return run;
  }

  /// 最近一批还没撤回的。
  Future<AvatarBatch?> latestBatch() async {
    if (!await backupDir.exists()) return null;
    final files = await backupDir
        .list()
        .where((f) => f is File && RegExp(r'batch-\d+\.json$').hasMatch(f.path))
        .cast<File>()
        .toList();
    if (files.isEmpty) return null;
    files.sort((a, b) => b.path.compareTo(a.path));
    return AvatarBatch.load(files.first);
  }

  /// 删掉这一批上传的头像。原来是取不到的外部网址的，删掉后就是没有头像；
  /// 在 Emby 里刷新这位演员的资料会重新写回网址。
  Future<AvatarRun> undo(AvatarBatch batch) async {
    final run = AvatarRun();
    for (final e in batch.entries) {
      // 上传明确失败的不删：删了反而会把原来能用的外链头像也删掉
      if (e.uploaded == false) continue;
      try {
        await emby.deletePrimaryImage(e.id);
        run.done.add(e.name);
      } catch (err) {
        run.failed.add('${e.name}：$err');
      }
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await batch.file.rename(
      batch.file.path.replaceFirst(RegExp(r'\.json$'), '.undone-$stamp.json'),
    );
    return run;
  }

  static Future<void> _pool<T>(
    List<T> items,
    Future<void> Function(T) work,
  ) async {
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        await work(items[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  }
}

enum AvatarState {
  none('没有头像'),
  local('有头像'),
  externalOk('外部网址，能取到'),
  externalBroken('外部网址，取不到');

  const AvatarState(this.label);

  final String label;
}

class AvatarActor {
  AvatarActor({
    required this.id,
    required this.name,
    required this.works,
    required this.hasImage,
  });

  final String id;
  final String name;
  final int works;
  final bool hasImage;
  AvatarState state = AvatarState.none;
  String imagePath = '';

  /// Gfriends 里找到的图片地址。
  String? gfriends;

  /// 要补的：没有头像，或者外部网址取不到（客户端只能显示灰色占位）。本地头像一律不动。
  bool get needsFix =>
      state == AvatarState.none || state == AvatarState.externalBroken;
}

class AvatarSurvey {
  AvatarSurvey(this.actors);

  /// 按作品数从多到少。
  final List<AvatarActor> actors;

  List<AvatarActor> get needsFix => actors.where((a) => a.needsFix).toList();

  List<AvatarActor> get fixable =>
      actors.where((a) => a.needsFix && a.gfriends != null).toList();

  int count(AvatarState s) => actors.where((a) => a.state == s).length;
}

class AvatarEntry {
  AvatarEntry({
    required this.id,
    required this.name,
    required this.before,
    required this.beforePath,
    required this.source,
    this.uploaded,
  });

  factory AvatarEntry.fromJson(Map<String, dynamic> j) => AvatarEntry(
    id: j['id'] as String,
    name: j['name'] as String,
    before: AvatarState.values.byName(j['before'] as String),
    beforePath: (j['before_path'] as String?) ?? '',
    source: (j['source'] as String?) ?? '',
    uploaded: j['uploaded'] as bool?,
  );

  final String id;
  final String name;
  final AvatarState before;
  final String beforePath;
  final String source;

  /// null：记了清单但还没传完（中断了）。撤回时当作传上去了。
  bool? uploaded;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'before': before.name,
    'before_path': beforePath,
    'source': source,
    'uploaded': ?uploaded,
  };
}

class AvatarBatch {
  AvatarBatch(this.file, this.time, this.entries);

  static Future<AvatarBatch> load(File file) async {
    final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return AvatarBatch(file, DateTime.parse(j['time'] as String), [
      for (final e in (j['uploaded'] as List))
        AvatarEntry.fromJson(e as Map<String, dynamic>),
    ]);
  }

  final File file;
  final DateTime time;
  final List<AvatarEntry> entries;

  int get uploadedCount => entries.where((e) => e.uploaded != false).length;

  Future<void>? _writing;

  /// 几位同时上传时清单会同时要写；排队写，每次写完整的一份。
  Future<void> save() {
    final previous = _writing ?? Future.value();
    final write = previous.then(
      (_) => file.writeAsString(
        const JsonEncoder.withIndent(' ').convert({
          'time': time.toIso8601String(),
          'uploaded': [for (final e in entries) e.toJson()],
        }),
        flush: true,
      ),
    );
    _writing = write;
    return write;
  }
}

class AvatarRun {
  final done = <String>[];
  final failed = <String>[];
  final skipped = <String>[];
}
