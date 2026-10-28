import 'package:flutter/material.dart';

import '../backend/import_tool.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置 → 备份（只在 Windows 上有）：导入、片库体检、补 tvshow.nfo 留下的备份，按批列出，自己决定删哪批。
/// 删除是真的删；导入的备份里是旧版本视频，删之前要多勾一下确认。规则在 backend/importer/backups.py。
class BackupsPage extends StatefulWidget {
  const BackupsPage({
    super.key,
    required this.services,
    @visibleForTesting this.initialList,
  });

  final AppServices services;

  /// 布局测试用：不跑导入工具，直接显示一份列表。
  final BackupList? initialList;

  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends State<BackupsPage> {
  BackupList? _list;
  String? _step;
  String? _error;

  @override
  void initState() {
    super.initState();
    _list = widget.initialList;
    if (_list == null) _load();
  }

  Future<void> _load() async {
    setState(() {
      _step = '正在读取备份';
      _error = null;
    });
    try {
      final tool = await widget.services.imports.ready();
      final list = await tool.backups();
      if (mounted) setState(() => _list = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  Future<void> _delete(BackupBatch b, BackupKind kind) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteDialog(batch: b, kind: kind),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _step = '正在删除';
      _error = null;
    });
    try {
      final tool = await widget.services.imports.ready();
      final list = await tool.deleteBackup(b);
      if (!mounted) return;
      setState(() => _list = list);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已删除，腾出 ${formatBytes(b.size)}')));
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
    final list = _list;
    final busy = _step != null;
    final note = TextStyle(fontSize: 12.5, height: 1.5, color: t.muted);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SubpageBar(
              title: '备份',
              actions: [
                RoundIconButton(
                  icon: Icons.refresh,
                  tooltip: '重新读取',
                  onTap: busy ? () {} : _load,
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
                        '导入、片库体检会把替换下来的旧版本和移走的杂项放进备份，方便撤回。'
                        '确认没问题了可以在这里删掉，腾出空间；删了的那批就不能撤回了。',
                        style: note,
                      ),
                      if (list != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          '位置：${list.root}　共 ${formatBytes(list.totalSize)}',
                          style: note,
                        ),
                      ],
                      if (busy) ...[
                        const SizedBox(height: 12),
                        Text('$_step…', style: TextStyle(color: t.ink)),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: t.ink)),
                      ],
                      if (list != null && list.batches.isEmpty)
                        const EmptyHint(
                          icon: Icons.inventory_2_outlined,
                          text: '没有备份',
                        ),
                      if (list != null)
                        for (final kind in list.kinds)
                          if (list.batches.any((b) => b.kind == kind.id)) ...[
                            const SizedBox(height: 20),
                            Text(
                              kind.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(kind.about, style: note),
                            const SizedBox(height: 8),
                            for (final b in list.batches.where(
                              (b) => b.kind == kind.id,
                            ))
                              _BatchRow(
                                batch: b,
                                enabled: !busy,
                                onDelete: () => _delete(b, kind),
                              ),
                          ],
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

String formatBytes(int bytes) => bytes >= 1 << 30
    ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
    : bytes >= 1 << 20
    ? '${(bytes / (1 << 20)).toStringAsFixed(0)} MB'
    : '${(bytes / 1024).ceil()} KB';

/// `2026-10-28 12:00:00` → `2026-10-28 12:00`。
String _when(BackupBatch b) =>
    b.created.length >= 16 ? b.created.substring(0, 16) : b.created;

String _status(BackupBatch b) => b.kind == 'series_nfo'
    ? '${b.items} 部'
    : b.undone
    ? '已撤回，只剩清单'
    : b.undoable
    ? '还能撤回'
    : '较早的一批，已不能在程序里撤回';

class _BatchRow extends StatelessWidget {
  const _BatchRow({
    required this.batch,
    required this.enabled,
    required this.onDelete,
  });

  final BackupBatch batch;
  final bool enabled;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final b = batch;
    final muted = TextStyle(
      fontSize: 12,
      color: t.muted,
      fontFeatures: tabular,
    );
    final parts = [
      if (b.items > 0 && b.kind != 'series_nfo') '${b.items} 项',
      if (b.videos > 0) '${b.videos} 个视频',
      formatBytes(b.size),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.lineSoft),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.kind == 'series_nfo' ? '全部' : _when(b),
                  style: TextStyle(color: t.ink, fontFeatures: tabular),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_status(b)} · ${parts.join(' · ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: enabled ? onDelete : null,
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}

/// 删除确认。有视频的批次要多勾一下「知道找不回来」，删除按钮才能点。
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({required this.batch, required this.kind});

  final BackupBatch batch;
  final BackupKind kind;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  bool _sure = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    final lines = [
      '${widget.kind.title}${b.kind == 'series_nfo' ? '' : '（${_when(b)}）'}，${formatBytes(b.size)}。',
      '会真的删除，不进回收站。',
      if (b.undoable) '这一批现在还能撤回，删了就不能撤回了。',
      if (b.kind == 'series_nfo') '删了以后 tools/series_nfo.py --rollback 就还原不了。',
    ];
    final needsTick = b.videos > 0;
    return AlertDialog(
      title: const Text('删除这批备份？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lines.join('\n'), style: const TextStyle(height: 1.5)),
          if (needsTick) ...[
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _sure,
              onChanged: (v) => setState(() => _sure = v ?? false),
              title: Text('里面有 ${b.videos} 个视频（被替换下来的旧版本），我知道删了就找不回来'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: needsTick && !_sure
              ? null
              : () => Navigator.pop(context, true),
          child: const Text('删除'),
        ),
      ],
    );
  }
}
