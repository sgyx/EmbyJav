import 'package:flutter/material.dart';

import '../backend/import_tool.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置 → 片库体检（只在 Windows 上有，要读写 Z: 盘）：找出片库里的杂项，选中的移到备份，能撤回。
/// 视频一律只列出来不动（硬约束 4）。规则在 backend/importer/health.py。
class LibraryHealthPage extends StatefulWidget {
  const LibraryHealthPage({
    super.key,
    required this.services,
    @visibleForTesting this.initialReport,
  });

  final AppServices services;

  /// 布局测试用：不跑导入工具，直接显示一份结果。
  final HealthReport? initialReport;

  @override
  State<LibraryHealthPage> createState() => _LibraryHealthPageState();
}

/// 每类最多列这么多条；再多也看不过来，数量和大小照样算全部的。
const _listLimit = 100;

class _LibraryHealthPageState extends State<LibraryHealthPage> {
  HealthReport? _report;
  final _selected = <String>{};
  final _open = <String>{};
  String? _step;
  String? _error;
  CleanResult? _result;
  List<String>? _undoProblems;

  @override
  void initState() {
    super.initState();
    final r = widget.initialReport;
    if (r != null) {
      _show(r);
    } else {
      _scan();
    }
  }

  void _show(HealthReport r) {
    _report = r;
    _selected
      ..clear()
      ..addAll([
        for (final c in r.categories)
          if (c.movable && c.selectedByDefault) c.id,
      ]);
    // 条目少的类直接展开，一眼看到是什么；多的收着
    _open
      ..clear()
      ..addAll([
        for (final c in r.categories)
          if (r.of(c.id).isNotEmpty && r.of(c.id).length <= 5) c.id,
      ]);
  }

  Future<void> _scan() async {
    setState(() {
      _step = '正在检查片库';
      _error = null;
    });
    try {
      final tool = await widget.services.imports.ready();
      final r = await tool.health();
      if (mounted) setState(() => _show(r));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  List<HealthFinding> get _chosen => [
    for (final f in _report?.findings ?? const <HealthFinding>[])
      if (_selected.contains(f.category)) f,
  ];

  Future<bool> _confirm(String title, String body, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _clean() async {
    final chosen = _chosen;
    final ok = await _confirm(
      '移走 ${chosen.length} 项',
      '移到片库旁边的 _localemby_backup\\cleanup 文件夹，不删除，可以撤回。视频不会动。',
      '移走',
    );
    if (!ok || !mounted) return;
    setState(() {
      _step = '正在移到备份';
      _error = null;
      _undoProblems = null;
    });
    try {
      final tool = await widget.services.imports.ready();
      final result = await tool.clean([for (final f in chosen) f.id]);
      final r = await tool.health();
      if (mounted) {
        setState(() {
          _result = result;
          _show(r);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  Future<void> _undo() async {
    final ok = await _confirm('撤回上次清理', '把上次移到备份的东西放回片库原来的位置。', '撤回');
    if (!ok || !mounted) return;
    setState(() {
      _step = '正在撤回';
      _error = null;
      _result = null;
    });
    try {
      final tool = await widget.services.imports.ready();
      final problems = await tool.undoClean();
      final r = await tool.health();
      if (mounted) {
        setState(() {
          _undoProblems = problems;
          _show(r);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final report = _report;
    final busy = _step != null;
    final note = TextStyle(fontSize: 12.5, height: 1.5, color: t.muted);
    final groups = [
      for (final c in report?.categories ?? const <HealthCategory>[])
        if (report!.of(c.id).isNotEmpty) (c, report.of(c.id)),
    ];
    final chosen = _chosen;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SubpageBar(
              title: '片库体检',
              actions: [
                RoundIconButton(
                  icon: Icons.refresh,
                  tooltip: '重新检查',
                  onTap: busy ? () {} : _scan,
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 24),
                    children: [
                      Text(
                        '找出片库里用不到的杂项，勾选的移到备份文件夹（不删除，能撤回）。'
                        '视频一律不动，有问题的只列出来。',
                        style: note,
                      ),
                      if (busy) ...[
                        const SizedBox(height: 12),
                        Text('$_step…', style: TextStyle(color: t.ink)),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _Box(
                          child: Text(_error!, style: TextStyle(color: t.ink)),
                        ),
                      ],
                      if (_result != null) ...[
                        const SizedBox(height: 12),
                        _Box(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '移走 ${_result!.moved.length} 项'
                                '${_result!.problems.isEmpty ? '' : '，${_result!.problems.length} 项没移动'}',
                                style: TextStyle(
                                  color: t.ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              for (final p in _result!.problems.take(20))
                                Text(
                                  p,
                                  style: TextStyle(fontSize: 12, color: t.ink2),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_undoProblems != null) ...[
                        const SizedBox(height: 12),
                        _Box(
                          child: Text(
                            _undoProblems!.isEmpty
                                ? '已撤回，东西都放回原处了'
                                : '已撤回，有 ${_undoProblems!.length} 项没能放回：\n${_undoProblems!.take(10).join('\n')}',
                            style: TextStyle(color: t.ink),
                          ),
                        ),
                      ],
                      if (report != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          '看了 ${report.folders} 个文件夹、${report.files} 个文件',
                          style: note,
                        ),
                        if (groups.isEmpty)
                          const EmptyHint(
                            icon: Icons.check_circle_outline,
                            text: '片库很干净，没有要处理的',
                          ),
                        for (final (c, items) in groups)
                          _Group(
                            category: c,
                            items: items,
                            selected: _selected.contains(c.id),
                            open: _open.contains(c.id),
                            enabled: !busy,
                            onSelect: (v) => setState(
                              () => v
                                  ? _selected.add(c.id)
                                  : _selected.remove(c.id),
                            ),
                            onToggle: () => setState(
                              () => _open.contains(c.id)
                                  ? _open.remove(c.id)
                                  : _open.add(c.id),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _BottomBar(
              count: chosen.length,
              bytes: chosen.fold(0, (s, f) => s + f.size),
              busy: busy,
              onClean: _clean,
              onUndo: report?.undoable == null ? null : _undo,
            ),
          ],
        ),
      ),
    );
  }
}

String _size(int bytes) => bytes >= 1 << 30
    ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
    : bytes >= 1 << 20
    ? '${(bytes / (1 << 20)).toStringAsFixed(0)} MB'
    : '${(bytes / 1024).ceil()} KB';

class _Box extends StatelessWidget {
  const _Box({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.line),
      ),
      child: child,
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.category,
    required this.items,
    required this.selected,
    required this.open,
    required this.enabled,
    required this.onSelect,
    required this.onToggle,
  });

  final HealthCategory category;
  final List<HealthFinding> items;
  final bool selected;
  final bool open;
  final bool enabled;
  final ValueChanged<bool> onSelect;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final bytes = items.fold(0, (s, f) => s + f.size);
    final muted = TextStyle(
      fontSize: 12,
      color: t.muted,
      fontFeatures: tabular,
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: selected ? t.line : t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: category.movable
                    ? Checkbox(
                        value: selected,
                        onChanged: enabled ? (v) => onSelect(v ?? false) : null,
                      )
                    : Tooltip(
                        message: '只列出来，不处理',
                        child: Icon(
                          Icons.info_outline,
                          size: 18,
                          color: t.muted,
                        ),
                      ),
              ),
              Expanded(
                child: Text(
                  category.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.ink, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text('${items.length} 项 · ${_size(bytes)}', style: muted),
              IconButton(
                tooltip: open ? '收起' : '展开',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                ),
                onPressed: onToggle,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Text(
              category.about,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: t.ink2),
            ),
          ),
          if (open) ...[
            const SizedBox(height: 6),
            for (final f in items.take(_listLimit))
              Padding(
                padding: const EdgeInsets.only(left: 40, top: 3),
                child: Text(
                  '${f.isDir ? '📁 ' : ''}${f.path.replaceAll('/', '\\')}'
                  '${f.note.isEmpty ? '' : '  （${f.note}）'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            if (items.length > _listLimit)
              Padding(
                padding: const EdgeInsets.only(left: 40, top: 4),
                child: Text(
                  '还有 ${items.length - _listLimit} 项没列出',
                  style: muted,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.count,
    required this.bytes,
    required this.busy,
    required this.onClean,
    required this.onUndo,
  });

  final int count;
  final int bytes;
  final bool busy;
  final VoidCallback onClean;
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
                child: const Text('撤回上次清理'),
              ),
            const Spacer(),
            Flexible(
              child: FilledButton(
                onPressed: busy || count == 0 ? null : onClean,
                child: Text(
                  count == 0 ? '没有选中的' : '移到备份（$count 项，${_size(bytes)}）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
