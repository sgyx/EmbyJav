import 'dart:async';

import 'package:flutter/material.dart';

import '../backend/import_tool.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'import_settings_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 导入：看预览，改认错的番号、选冲突处理方式，一次确认导入；最近一批可以撤回。
/// 文件操作都在导入工具里做（backend/cli.py，在本机按需运行），这里只是界面。只在 Windows 上有。
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.services, required this.onReload});

  final AppServices services;

  /// 导入完成后重新读片库。
  final Future<void> Function() onReload;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  List<ImportItem>? _items;
  String? _error;
  bool _busy = false;

  /// 正在导入时的进度文字；null 表示没在导入。
  String? _step;
  ImportRun? _lastRun;

  /// 这一批导入后 Emby 扫到哪了；null 表示没通知过 Emby。
  _Scan? _scan;

  /// 连着导两批时，前一批的等待结果不能盖掉后一批的状态。
  int _scanGen = 0;

  /// 每个操作前都拿一次：顺便把最新的设置写给导入工具。
  Future<ImportTool> _tool() => widget.services.imports.ready();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await (await _tool()).plan();
      if (!mounted) return;
      setState(() => _items = items);
      unawaited(widget.services.imports.refresh());
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _override(ImportItem item, {String? code, String? action}) =>
      _guard(() async {
        final items = await (await _tool()).override(
          item.id,
          code: code,
          action: action,
        );
        if (mounted) setState(() => _items = items);
      });

  Future<void> _editCode(ImportItem item) async {
    final controller = TextEditingController(text: item.code ?? '');
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('番号'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: '比如 ABP-123',
            helperText: item.files.first.sourceName,
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) {
      await _override(item, code: code.trim());
    }
  }

  Future<void> _import(List<ImportItem> ready) => _guard(() async {
    setState(() {
      _step = '准备';
      _lastRun = null;
      _scan = null;
    });
    try {
      final run = await (await _tool()).runImport(
        ids: [for (final i in ready) i.id],
        onProgress: (step) {
          if (mounted) setState(() => _step = step);
        },
      );
      if (mounted) setState(() => _lastRun = run);
      if (run.results.any((r) => r.status == 'done')) {
        // 扫描要几十秒到几分钟，不占着按钮等；扫完自己重新读片库
        unawaited(_refreshEmby());
        // 想要清单里刚导入的标为已入库。Emby 还在扫描，片库里暂时没有，直接按这批的番号标
        final done = {
          for (final r in run.results)
            if (r.status == 'done') codeKey(r.code),
        };
        widget.services.wants
            .reconcile({...widget.services.repo.codeKeys(), ...done})
            .catchError((_) {});
      }
    } finally {
      if (mounted) setState(() => _step = null);
      await _load();
    }
  });

  /// 让 Emby 扫描媒体库的变化，扫完重新读片库。用的是这台设备已有的登录，账号要是 Emby 管理员。
  ///
  /// 以前只通知不等：`/Library/Refresh` 回 204 时扫描才刚开始，要用户自己估时间点「重新读取片库」，
  /// 点早了看不到新片，就以为要去 Emby 网页里手动扫描（2026-10-29 用户反馈；日志里 Emby 41 秒就扫完了）。
  /// 离开导入页也照样等完、读片库：[onReload] 是外层的，不跟着这一页走。
  Future<void> _refreshEmby() async {
    final gen = ++_scanGen;
    final onReload = widget.onReload;
    final messenger = ScaffoldMessenger.of(context);
    void show(_Scan s) {
      if (mounted && gen == _scanGen) setState(() => _scan = s);
    }

    show(_Scan.scanning);
    final bool finished;
    try {
      finished = await widget.services.client.refreshLibraryAndWait();
    } catch (e) {
      show(_Scan.failed);
      messenger.showSnackBar(
        SnackBar(content: Text('没能通知 Emby 扫描（$e），请在 Emby 里手动扫描媒体库')),
      );
      return;
    }
    if (!finished) {
      show(_Scan.timeout);
      return;
    }
    show(_Scan.loading);
    try {
      await onReload();
      show(_Scan.loaded);
    } catch (_) {
      show(_Scan.timeout);
    }
  }

  Future<void> _undo() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤回最近一批？'),
        content: const Text('视频移回待导入文件夹并恢复原名，删掉生成的资料文件；被替换的旧版本放回片库。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('撤回'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(() async {
      final problems = await (await _tool()).undo();
      unawaited(_refreshEmby());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            problems.isEmpty
                ? '已撤回'
                : '已撤回，有 ${problems.length} 处没能复原：${problems.first}',
          ),
        ),
      );
      setState(() => _lastRun = null);
      await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final ready = [
      for (final i in items ?? <ImportItem>[])
        if (i.status == 'ready') i,
    ];
    final running = _step != null;
    final undoable = widget.services.imports.status.value?.undoable;

    return PageScaffold(
      title: '导入',
      subtitle: items == null ? null : '${ready.length} 部可导入',
      actions: [
        RoundIconButton(
          icon: Icons.refresh,
          tooltip: '重新扫描',
          onTap: running ? () {} : _load,
        ),
      ],
      body: _error != null
          ? _Unavailable(
              message: _error!,
              onSettings: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ImportSettingsPage(services: widget.services),
                  ),
                );
                await _load();
              },
              onRetry: _load,
            )
          : items == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (running || _lastRun != null)
                  _JobPanel(
                    step: _step,
                    run: _lastRun,
                    scan: _scan,
                    onReload: widget.onReload,
                  ),
                Expanded(
                  child: items.isEmpty
                      ? const EmptyHint(
                          icon: Icons.move_to_inbox_outlined,
                          text: '待导入文件夹是空的',
                        )
                      : ListView(
                          padding: EdgeInsets.fromLTRB(
                            pagePadding(context),
                            0,
                            pagePadding(context),
                            24,
                          ),
                          children: [
                            for (final (title, status) in const [
                              ('需要填番号', 'unrecognized'),
                              ('可导入', 'ready'),
                              ('下载中', 'downloading'),
                              ('已跳过', 'skipped'),
                            ])
                              if (items.any((i) => i.status == status)) ...[
                                _GroupTitle(title),
                                for (final i in items.where(
                                  (i) => i.status == status,
                                ))
                                  _ItemCard(
                                    item: i,
                                    enabled: !_busy && !running,
                                    onEditCode: () => _editCode(i),
                                    onAction: (a) => _override(i, action: a),
                                  ),
                              ],
                          ],
                        ),
                ),
                _BottomBar(
                  readyCount: ready.length,
                  busy: _busy || running,
                  onImport: () => _import(ready),
                  onUndo: undoable == null || running ? null : _undo,
                ),
              ],
            ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

String _size(int bytes) => bytes >= 1 << 30
    ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
    : '${(bytes / (1 << 20)).toStringAsFixed(0)} MB';

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.enabled,
    required this.onEditCode,
    required this.onAction,
  });

  final ImportItem item;
  final bool enabled;
  final VoidCallback onEditCode;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final muted = TextStyle(
      fontSize: 12,
      color: t.muted,
      fontFeatures: tabular,
    );
    final labels = [
      ...item.versions.map((v) => v == 'C' ? '中文字幕' : (v == 'UC' ? '无码' : v)),
      if (item.multiPart) '${item.files.length} 段',
      if (item.vr) 'VR',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  item.code ?? '认不出番号',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: item.code == null ? t.muted : t.ink,
                  ),
                ),
              ),
              if (item.status != 'downloading')
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  tooltip: '改番号',
                  onPressed: enabled ? onEditCode : null,
                ),
              const SizedBox(width: 4),
              Expanded(
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [for (final l in labels) _Badge(l)],
                ),
              ),
              Text(_size(item.totalSize), style: muted),
            ],
          ),
          const SizedBox(height: 4),
          for (final f in item.files.take(6))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                item.folder == null
                    ? f.sourceName
                    : '${f.sourceName}  →  ${item.folder}/${f.targetName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
          if (item.files.length > 6)
            Text('…共 ${item.files.length} 个文件', style: muted),
          if (item.conflicts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '片库已有：${item.conflicts.join('、')}',
              style: TextStyle(fontSize: 12.5, color: t.ink2),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (a, label) in const [
                  ('replace', '替换'),
                  ('keep', '作为新版本保留'),
                  ('skip', '跳过'),
                ])
                  Pill(
                    label: label,
                    selected: item.action == a,
                    onTap: enabled ? () => onAction(a) : () {},
                  ),
              ],
            ),
          ] else if (item.status == 'ready' || item.status == 'skipped')
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: enabled
                    ? () => onAction(
                        item.status == 'skipped' ? 'replace' : 'skip',
                      )
                    : null,
                child: Text(item.status == 'skipped' ? '恢复导入' : '这部先不导入'),
              ),
            ),
          for (final n in item.notes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(n, style: TextStyle(fontSize: 12, color: t.ink2)),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: t.sunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusBadge),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: t.ink2)),
    );
  }
}

/// 导入后等 Emby 的几个阶段。
enum _Scan {
  scanning('Emby 正在扫描新文件，扫完会自动读进来（一般不到一分钟）。'),
  loading('Emby 扫完了，正在重新读取片库…'),
  loaded('新片已经读进来了，首页和片库里能看到。'),
  timeout('Emby 还没扫完，过一会儿点「重新读取片库」。'),
  failed('没能通知 Emby 扫描，请在 Emby 里手动扫描媒体库，再点「重新读取片库」。');

  const _Scan(this.text);

  final String text;
}

class _JobPanel extends StatelessWidget {
  const _JobPanel({
    required this.step,
    required this.run,
    required this.scan,
    required this.onReload,
  });

  /// 正在导入时的进度；null 表示已经结束，看 [run]。
  final String? step;
  final ImportRun? run;
  final _Scan? scan;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final results = run?.results ?? const <ImportResult>[];
    final done = results.where((r) => r.status == 'done').toList();
    final failed = results.where((r) => r.status == 'failed').toList();
    return Container(
      margin: EdgeInsets.fromLTRB(pad, 0, pad, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.line),
      ),
      child: step != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('正在导入：$step', style: TextStyle(color: t.ink)),
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                Text(
                  '刮削资料一部要几十秒，导入完成前不要关闭软件。',
                  style: TextStyle(fontSize: 12, color: t.muted),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '这一批：导入 ${done.length} 部${failed.isEmpty ? '' : '，失败 ${failed.length} 部'}',
                  style: TextStyle(color: t.ink, fontWeight: FontWeight.w600),
                ),
                for (final f in failed)
                  Text(
                    '${f.code}：${f.message}',
                    style: TextStyle(fontSize: 12, color: t.ink2),
                  ),
                if (done.isNotEmpty && scan != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (scan == _Scan.scanning || scan == _Scan.loading) ...[
                        const SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          scan!.text,
                          style: TextStyle(fontSize: 12, color: t.muted),
                        ),
                      ),
                      // 自动读之外留着手动的：Emby 扫得慢、或者通知失败后自己去 Emby 扫过
                      if (scan != _Scan.loading && scan != _Scan.loaded)
                        TextButton(
                          onPressed: onReload,
                          child: const Text('重新读取片库'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

/// 导入用不了（多半是还没设置文件夹）：说明原因，去设置。
class _Unavailable extends StatelessWidget {
  const _Unavailable({
    required this.message,
    required this.onSettings,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EmptyHint(icon: Icons.tune, text: message),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(onPressed: onSettings, child: const Text('去设置')),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ],
    ),
  );
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.readyCount,
    required this.busy,
    required this.onImport,
    required this.onUndo,
  });

  final int readyCount;
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    return Container(
      padding: EdgeInsets.fromLTRB(pad, 10, pad, 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.lineSoft)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (onUndo != null)
              TextButton(
                onPressed: busy ? null : onUndo,
                child: const Text('撤回上一批'),
              ),
            const Spacer(),
            FilledButton.icon(
              icon: const Icon(Icons.move_to_inbox, size: 18),
              label: Text(readyCount == 0 ? '没有可导入的' : '导入 $readyCount 部'),
              onPressed: busy || readyCount == 0 ? null : onImport,
            ),
          ],
        ),
      ),
    );
  }
}
