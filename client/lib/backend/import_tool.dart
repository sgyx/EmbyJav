import 'dart:convert';
import 'dart:io';

import '../library/wants.dart' show Release;

/// 导入工具：Windows 版客户端在本机按需运行它，读它打印的 JSON（输出约定见 backend/cli.py）。
///
/// 不常驻、不开端口（用户 2026-10-28 定：导入不需要实时，打开软件时手动点）。
/// 安装版里它是随程序带的 `tools\embyjav-tool\embyjav-tool.exe`（Python 和刮削都打包在里面，用户不用装任何东西）；
/// 开发时用仓库里的 `backend/cli.py`。设置由客户端写成 JSON 文件传给它（[settingsPath]），不读 .env。
class ImportTool {
  ImportTool({
    required this.command,
    required this.settingsPath,
    this.environment = const {},
  });

  /// 启动命令的前半段：安装版是 `[embyjav-tool.exe]`，开发时是 `[python, …/backend/cli.py]`。
  final List<String> command;

  /// 客户端写的设置文件。
  final String settingsPath;

  /// 额外的环境变量（测试里用来换成假的刮削）。
  final Map<String, String> environment;

  static String _join(List<String> parts) => parts.join(Platform.pathSeparator);

  /// 找导入工具：先找随安装包带的 exe，再找仓库里的 backend/cli.py（开发时）。找不到返回 null。
  static Future<ImportTool?> locate({
    required String settingsPath,
    Map<String, String> environment = const {},
  }) async {
    final appDir = File(Platform.resolvedExecutable).parent.path;
    final bundled = _join([
      appDir,
      'tools',
      'embyjav-tool',
      'embyjav-tool.exe',
    ]);
    if (File(bundled).existsSync()) {
      return ImportTool(
        command: [bundled],
        settingsPath: settingsPath,
        environment: environment,
      );
    }
    // 开发时：从程序位置或当前目录往上找仓库
    String? backend;
    for (final start in [Platform.resolvedExecutable, Directory.current.path]) {
      var dir = Directory(start).existsSync()
          ? Directory(start)
          : File(start).parent;
      for (var i = 0; i < 10 && backend == null; i++) {
        if (File(_join([dir.path, 'backend', 'cli.py'])).existsSync()) {
          backend = _join([dir.path, 'backend']);
        }
        if (dir.parent.path == dir.path) break;
        dir = dir.parent;
      }
    }
    if (backend == null) return null;
    final cli = _join([backend, 'cli.py']);
    // 优先用仓库里的虚拟环境（装好了刮削要的包）；`python` 可能是 Python 2 或微软商店的占位程序，要实际看版本
    for (final py in [
      [
        _join([backend, '.venv', 'Scripts', 'python.exe']),
      ],
      [
        _join([backend, '.venv', 'bin', 'python']),
      ],
      ['py', '-3'],
      ['python3'],
      ['python'],
    ]) {
      try {
        final r = await Process.run(py.first, [
          ...py.skip(1),
          '-c',
          'import sys; print(sys.version_info >= (3, 10))',
        ]);
        if (r.exitCode == 0 && '${r.stdout}'.trim() == 'True') {
          return ImportTool(
            command: [...py, cli],
            settingsPath: settingsPath,
            environment: environment,
          );
        }
      } on ProcessException {
        // 没有这个命令，试下一个
      }
    }
    throw ImportToolException('找不到 Python 3.10 以上（开发环境）；安装版不需要 Python');
  }

  /// 跑一个命令，返回最后一行 JSON。[onLine] 收到中间的进度行。
  Future<Map<String, dynamic>> _run(
    List<String> args, {
    void Function(Map<String, dynamic>)? onLine,
  }) async {
    final process = await Process.start(
      command.first,
      [...command.skip(1), '--settings', settingsPath, ...args],
      environment: {
        'PYTHONIOENCODING': 'utf-8',
        'PYTHONUTF8': '1',
        ...environment,
      },
    );
    // 容错解码：第三方库偶尔打出非 UTF-8 的字节，严格解码会抛异常，把真正的报错盖掉
    const decoder = Utf8Decoder(allowMalformed: true);
    final stderr = process.stderr.transform(decoder).join();
    Map<String, dynamic>? last;
    await for (final line
        in process.stdout.transform(decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      final Map<String, dynamic> json;
      try {
        json = jsonDecode(line) as Map<String, dynamic>;
      } on FormatException {
        continue; // 不是 JSON 的输出（比如第三方库的提示）忽略
      }
      if (json.containsKey('progress')) {
        onLine?.call(json);
      } else {
        last = json;
      }
    }
    final code = await process.exitCode;
    final err = await stderr;
    if (last != null && last['error'] != null) {
      throw ImportToolException(last['error'] as String);
    }
    if (code != 0 || last == null) {
      final tail = err
          .trim()
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .lastOrNull;
      throw ImportToolException(
        '导入工具出错（退出码 $code）${tail == null ? '' : '：$tail'}',
      );
    }
    return last;
  }

  Future<ImportStatus> status() async =>
      ImportStatus.fromJson(await _run(['status']));

  Future<List<ImportItem>> plan() async => _items(await _run(['plan']));

  /// 改番号（[code]）或冲突处理（[action]：replace / keep / skip / auto 恢复默认）；返回新的预览。
  Future<List<ImportItem>> override(
    String id, {
    String? code,
    String? action,
  }) async => _items(
    await _run([
      'override',
      id,
      if (code != null) ...['--code', code],
      if (action != null) ...['--action', action],
    ]),
  );

  /// 执行导入。刮削一部要几十秒，[onProgress] 收到「刮削资料」「导入 ABP-123」这样的进度。
  Future<ImportRun> runImport({
    List<String>? ids,
    void Function(String step)? onProgress,
  }) async => ImportRun.fromJson(
    await _run([
      'import',
      if (ids != null) ...['--ids', ids.join(',')],
    ], onLine: (j) => onProgress?.call(j['progress'] as String)),
  );

  /// 撤回最近一批；返回没能复原的问题（通常为空）。
  Future<List<String>> undo() async {
    final body = await _run(['undo']);
    return [for (final p in (body['problems'] as List? ?? const [])) '$p'];
  }

  /// 片库体检（只读）。
  Future<HealthReport> health() async =>
      HealthReport.fromJson(await _run(['health']));

  /// 把选中的杂项移到备份。只有能移的几类会动，视频一律不动（后台程序再检查一遍）。
  Future<CleanResult> clean(List<String> ids) async =>
      CleanResult.fromJson(await _run(['clean', '--ids', ids.join(',')]));

  /// 撤回最近一次清理；返回没能复原的问题（通常为空）。
  Future<List<String>> undoClean() async {
    final body = await _run(['clean-undo']);
    return [for (final p in (body['problems'] as List? ?? const [])) '$p'];
  }

  /// 列出备份（导入替换下来的旧版本、片库体检移走的、补 tvshow.nfo 时的）。
  Future<BackupList> backups() async =>
      BackupList.fromJson(await _run(['backups']));

  /// 真的删掉一批备份；返回删完后的列表。
  Future<BackupList> deleteBackup(BackupBatch b) async =>
      BackupList.fromJson(await _run(['backup-delete', b.kind, b.name]));

  /// 检查订阅演员的新片。演员名有日文，写进请求文件传过去（放在设置文件旁边），不放命令行。
  /// [actors]：`{name, source_id, since, codes}`，codes 是这位演员在库里的几部片的番号（来源网站按它认人）。
  /// [onProgress] 收到「三上悠亜（1/5）」这样的进度。
  Future<ReleaseCheck> releases(
    List<Map<String, Object>> actors, {
    void Function(String step)? onProgress,
  }) async {
    final request = File(
      '${File(settingsPath).parent.path}${Platform.pathSeparator}releases_request.json',
    );
    await request.writeAsString(jsonEncode({'actors': actors}));
    return ReleaseCheck.fromJson(
      await _run([
        'releases',
        '--request',
        request.path,
      ], onLine: (j) => onProgress?.call(j['progress'] as String)),
    );
  }

  /// 刮削站点和默认地址（设置页「站点地址」用）。设置文件里没填文件夹也能用。
  Future<List<ScraperSite>> sites() async => [
    for (final s in ((await _run(['sites']))['sites'] as List))
      ScraperSite.fromJson(s as Map<String, dynamic>),
  ];

  List<ImportItem> _items(Map<String, dynamic> body) => [
    for (final i in (body['items'] as List))
      ImportItem.fromJson(i as Map<String, dynamic>),
  ];
}

/// 一个刮削站点（backend/importer/service.py 的 sites()）。
class ScraperSite {
  ScraperSite({
    required this.id,
    required this.name,
    required this.defaultUrl,
    required this.groups,
  });

  factory ScraperSite.fromJson(Map<String, dynamic> j) => ScraperSite(
    id: j['id'] as String,
    name: j['name'] as String? ?? j['id'] as String,
    defaultUrl: j['default_url'] as String? ?? '',
    groups: [for (final g in (j['groups'] as List? ?? const [])) '$g'],
  );

  final String id;
  final String name;
  final String defaultUrl;

  /// 刮哪类片：normal（普通番号）/ fc2 / cid / getchu / gyutto。
  final List<String> groups;

  /// 给人看的「刮哪类片」。
  String get groupLabel => groups
      .map(
        (g) => switch (g) {
          'normal' => '普通番号',
          'fc2' => 'FC2',
          'cid' => 'DMM 编号',
          'getchu' => 'Getchu',
          'gyutto' => 'Gyutto',
          _ => g,
        },
      )
      .join('、');
}

class ImportToolException implements Exception {
  ImportToolException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ImportStatus {
  ImportStatus({
    required this.pending,
    required this.unrecognized,
    this.undoable,
  });

  factory ImportStatus.fromJson(Map<String, dynamic> j) => ImportStatus(
    pending: (j['pending'] as num?)?.toInt() ?? 0,
    unrecognized: (j['unrecognized'] as num?)?.toInt() ?? 0,
    undoable: j['undoable'] as String?,
  );

  /// 可以导入的作品数。
  final int pending;

  /// 认不出番号、要手动填的文件数。
  final int unrecognized;

  /// 能撤回的最近一批的批次号。
  final String? undoable;

  /// 红点：有东西等着处理。
  int get attention => pending + unrecognized;
}

class ImportFile {
  ImportFile({
    required this.source,
    required this.targetName,
    required this.size,
  });

  factory ImportFile.fromJson(Map<String, dynamic> j) => ImportFile(
    source: j['source'] as String,
    targetName: j['target_name'] as String,
    size: (j['size'] as num?)?.toInt() ?? 0,
  );

  final String source;
  final String targetName;
  final int size;

  /// 原文件名（不含目录）。后台程序在 Windows 上，路径分隔符是反斜杠。
  String get sourceName => source.split(RegExp(r'[\\/]')).last;
}

/// 导入预览里的一部作品。字段和 backend/importer/plan.py 的 PlanItem 一一对应。
class ImportItem {
  ImportItem({
    required this.id,
    required this.status,
    required this.code,
    required this.versions,
    required this.multiPart,
    required this.vr,
    required this.files,
    required this.folder,
    required this.conflicts,
    required this.action,
    required this.notes,
  });

  factory ImportItem.fromJson(Map<String, dynamic> j) => ImportItem(
    id: j['id'] as String,
    status: j['status'] as String,
    code: j['code'] as String?,
    versions: [for (final v in (j['versions'] as List? ?? const [])) '$v'],
    multiPart: j['multi_part'] == true,
    vr: j['vr'] == true,
    files: [
      for (final f in (j['files'] as List? ?? const []))
        ImportFile.fromJson(f as Map<String, dynamic>),
    ],
    folder: j['folder'] as String?,
    conflicts: [for (final c in (j['conflicts'] as List? ?? const [])) '$c'],
    action: j['action'] as String? ?? 'skip',
    notes: [for (final n in (j['notes'] as List? ?? const [])) '$n'],
  );

  final String id;

  /// ready / downloading / unrecognized / skipped
  final String status;
  final String? code;
  final List<String> versions;
  final bool multiPart;
  final bool vr;
  final List<ImportFile> files;
  final String? folder;
  final List<String> conflicts;

  /// import / replace / keep / skip
  final String action;
  final List<String> notes;

  int get totalSize => files.fold(0, (s, f) => s + f.size);
}

class ImportResult {
  ImportResult({
    required this.code,
    required this.status,
    required this.message,
  });

  factory ImportResult.fromJson(Map<String, dynamic> j) => ImportResult(
    code: j['code'] as String? ?? '',
    status: j['status'] as String? ?? '',
    message: j['message'] as String? ?? '',
  );

  final String code;

  /// done / failed / skipped
  final String status;
  final String message;
}

class ImportRun {
  ImportRun({required this.batch, required this.results});

  factory ImportRun.fromJson(Map<String, dynamic> j) => ImportRun(
    batch: j['batch'] as String? ?? '',
    results: [
      for (final r in (j['results'] as List? ?? const []))
        ImportResult.fromJson(r as Map<String, dynamic>),
    ],
  );

  final String batch;
  final List<ImportResult> results;
}

/// 片库体检的一类。字段和 backend/importer/health.py 的 CATEGORIES 一一对应。
class HealthCategory {
  HealthCategory({
    required this.id,
    required this.title,
    required this.about,
    required this.movable,
    required this.selectedByDefault,
  });

  factory HealthCategory.fromJson(Map<String, dynamic> j) => HealthCategory(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    about: j['about'] as String? ?? '',
    movable: j['movable'] == true,
    selectedByDefault: j['default'] == true,
  );

  final String id;
  final String title;
  final String about;

  /// 能移到备份；不能的只列出来。
  final bool movable;
  final bool selectedByDefault;
}

class HealthFinding {
  HealthFinding({
    required this.id,
    required this.category,
    required this.path,
    required this.size,
    required this.isDir,
    required this.note,
  });

  factory HealthFinding.fromJson(Map<String, dynamic> j) => HealthFinding(
    id: j['id'] as String,
    category: j['category'] as String,
    path: j['path'] as String,
    size: (j['size'] as num?)?.toInt() ?? 0,
    isDir: j['is_dir'] == true,
    note: j['note'] as String? ?? '',
  );

  final String id;
  final String category;

  /// 相对片库的路径，用 / 分隔。
  final String path;
  final int size;
  final bool isDir;
  final String note;
}

class HealthReport {
  HealthReport({
    required this.folders,
    required this.files,
    required this.categories,
    required this.findings,
    this.undoable,
  });

  factory HealthReport.fromJson(Map<String, dynamic> j) => HealthReport(
    folders: (j['folders'] as num?)?.toInt() ?? 0,
    files: (j['files'] as num?)?.toInt() ?? 0,
    categories: [
      for (final c in (j['categories'] as List? ?? const []))
        HealthCategory.fromJson(c as Map<String, dynamic>),
    ],
    findings: [
      for (final f in (j['findings'] as List? ?? const []))
        HealthFinding.fromJson(f as Map<String, dynamic>),
    ],
    undoable: j['undoable'] as String?,
  );

  final int folders;
  final int files;
  final List<HealthCategory> categories;
  final List<HealthFinding> findings;

  /// 能撤回的最近一次清理。
  final String? undoable;

  List<HealthFinding> of(String category) =>
      findings.where((f) => f.category == category).toList();
}

class CleanResult {
  CleanResult({
    required this.batch,
    required this.moved,
    required this.problems,
  });

  factory CleanResult.fromJson(Map<String, dynamic> j) => CleanResult(
    batch: j['batch'] as String? ?? '',
    moved: [for (final m in (j['moved'] as List? ?? const [])) '$m'],
    problems: [for (final p in (j['problems'] as List? ?? const [])) '$p'],
  );

  final String batch;
  final List<String> moved;
  final List<String> problems;
}

/// 一批备份。字段和 backend/importer/backups.py 的 Batch 一一对应。
class BackupBatch {
  BackupBatch({
    required this.kind,
    required this.name,
    required this.created,
    required this.undone,
    required this.undoable,
    required this.items,
    required this.files,
    required this.size,
    required this.videos,
  });

  factory BackupBatch.fromJson(Map<String, dynamic> j) => BackupBatch(
    kind: j['kind'] as String,
    name: j['name'] as String,
    created: j['created'] as String? ?? '',
    undone: j['undone'] == true,
    undoable: j['undoable'] == true,
    items: (j['items'] as num?)?.toInt() ?? 0,
    files: (j['files'] as num?)?.toInt() ?? 0,
    size: (j['size'] as num?)?.toInt() ?? 0,
    videos: (j['videos'] as num?)?.toInt() ?? 0,
  );

  /// import / cleanup / series_nfo
  final String kind;
  final String name;
  final String created;

  /// 已经撤回过，剩下的只是清单。
  final bool undone;

  /// 现在还能撤回（这一类里最近一批没撤回的）。
  final bool undoable;
  final int items;
  final int files;
  final int size;

  /// 里面有几个视频（导入替换下来的旧版本）。
  final int videos;
}

class BackupKind {
  BackupKind({required this.id, required this.title, required this.about});

  factory BackupKind.fromJson(Map<String, dynamic> j) => BackupKind(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    about: j['about'] as String? ?? '',
  );

  final String id;
  final String title;
  final String about;
}

class BackupList {
  BackupList({required this.root, required this.kinds, required this.batches});

  factory BackupList.fromJson(Map<String, dynamic> j) => BackupList(
    root: j['root'] as String? ?? '',
    kinds: [
      for (final k in (j['kinds'] as List? ?? const []))
        BackupKind.fromJson(k as Map<String, dynamic>),
    ],
    batches: [
      for (final b in (j['batches'] as List? ?? const []))
        BackupBatch.fromJson(b as Map<String, dynamic>),
    ],
  );

  /// 备份根目录（`Z:\_localemby_backup`）。
  final String root;
  final List<BackupKind> kinds;
  final List<BackupBatch> batches;

  int get totalSize => batches.fold(0, (s, b) => s + b.size);
}

/// 检查新片的结果（backend/importer/releases.py 的 check）。
class ReleaseCheck {
  ReleaseCheck({required this.source, required this.actors});

  factory ReleaseCheck.fromJson(Map<String, dynamic> j) => ReleaseCheck(
    source: j['source'] as String? ?? '',
    actors: [
      for (final a in (j['actors'] as List? ?? const []))
        ActorReleases.fromJson(a as Map<String, dynamic>),
    ],
  );

  final String source;
  final List<ActorReleases> actors;
}

class ActorReleases {
  ActorReleases({
    required this.name,
    required this.sourceId,
    required this.note,
    required this.error,
    required this.releases,
  });

  factory ActorReleases.fromJson(Map<String, dynamic> j) => ActorReleases(
    name: j['name'] as String,
    sourceId: j['source_id'] as String? ?? '',
    note: j['note'] as String? ?? '',
    error: j['error'] as String? ?? '',
    releases: [
      for (final r in (j['releases'] as List? ?? const []))
        Release.fromJson(r as Map<String, dynamic>),
    ],
  );

  final String name;
  final String sourceId;
  final String note;
  final String error;
  final List<Release> releases;
}
