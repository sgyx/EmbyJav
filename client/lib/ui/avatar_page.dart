import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../library/avatar_fill.dart';
import '../library/gfriends.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置 → 演员头像：检查缺头像的演员，用 Gfriends 头像库补上，可以撤回最近一批。
/// 以前是要配 .env 的单独脚本（tools/gfriends_avatars.py），现在用当前登录的 Emby 账号。
class AvatarPage extends StatefulWidget {
  const AvatarPage({
    super.key,
    required this.services,
    required this.onReload,
    @visibleForTesting this.initialSurvey,
  });

  final AppServices services;

  /// 布局测试用：直接显示一份检查结果。
  final AvatarSurvey? initialSurvey;

  /// 补完、撤回后重新读取片库，演员页才会拿到新头像。
  final Future<void> Function() onReload;

  @override
  State<AvatarPage> createState() => _AvatarPageState();
}

/// 第一次建议先补这么多位，在演员页确认头像出来了再补全部。
const _trialCount = 20;

/// 列表最多显示这么多位，几千位演员全画出来没有意义。
const _listLimit = 300;

class _AvatarPageState extends State<AvatarPage> {
  late final _proxy = TextEditingController(
    text: widget.services.imports.settings.value.proxy,
  );
  bool? _admin;
  AvatarBatch? _batch;
  late AvatarSurvey? _survey = widget.initialSurvey;
  AvatarRun? _run;
  String _runTitle = '';
  String? _error;

  /// 正在做什么；null 表示空闲。
  String? _step;
  int _done = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    widget.services.client.isAdministrator().then(
      (v) => mounted ? setState(() => _admin = v) : null,
      onError: (_) {},
    );
    _loadBatch();
  }

  @override
  void dispose() {
    _proxy.dispose();
    super.dispose();
  }

  Future<AvatarFill> _fill() async {
    await widget.services.imports.saveProxy(_proxy.text.trim());
    final dir = await getApplicationSupportDirectory();
    return AvatarFill(
      emby: widget.services.client,
      gfriends: Gfriends(cacheDir: dir, proxy: _proxy.text),
      backupDir: Directory('${dir.path}${Platform.pathSeparator}avatar_backup'),
    );
  }

  Future<void> _loadBatch() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final batch = await AvatarFill(
        emby: widget.services.client,
        gfriends: Gfriends(cacheDir: dir),
        backupDir: Directory(
          '${dir.path}${Platform.pathSeparator}avatar_backup',
        ),
      ).latestBatch();
      if (mounted) setState(() => _batch = batch);
    } catch (_) {
      // 取不到程序数据目录（测试环境）时只是不显示撤回
    }
  }

  void _progress(String step, int done, int total) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _done = done;
      _total = total;
    });
  }

  Future<void> _check() async {
    setState(() {
      _error = null;
      _run = null;
      _survey = null;
    });
    _progress('检查头像', 0, 0);
    try {
      final fill = await _fill();
      final survey = await fill.survey(
        widget.services.repo.actorStats(),
        onProgress: _progress,
      );
      if (mounted) setState(() => _survey = survey);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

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

  Future<void> _apply(List<AvatarActor> todo) async {
    final ok = await _confirm(
      '补 ${todo.length} 位演员的头像',
      '从 Gfriends 下载头像上传到 Emby。只改 Emby 里的演员图片，不动 NAS 上的文件；补完可以撤回。',
      '开始',
    );
    if (!ok || !mounted) return;
    setState(() => _error = null);
    _progress('补头像', 0, todo.length);
    try {
      final fill = await _fill();
      final run = await fill.apply(
        todo,
        onProgress: (d, t) => _progress('补头像', d, t),
      );
      if (!mounted) return;
      setState(() {
        _run = run;
        _runTitle = '补上 ${run.done.length} 位';
        _survey = null;
      });
      _progress('重新读取片库', 0, 0);
      await widget.onReload();
      await _loadBatch();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  Future<void> _undo(AvatarBatch batch) async {
    final ok = await _confirm(
      '撤回上次补的头像',
      '删掉上次上传的 ${batch.uploadedCount} 张头像。原来是取不到的外部网址的，撤回后是没有头像。',
      '撤回',
    );
    if (!ok || !mounted) return;
    setState(() => _error = null);
    _progress('撤回', 0, 0);
    try {
      final run = await (await _fill()).undo(batch);
      if (!mounted) return;
      setState(() {
        _run = run;
        _runTitle = '撤回 ${run.done.length} 位';
        _survey = null;
      });
      _progress('重新读取片库', 0, 0);
      await widget.onReload();
      await _loadBatch();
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
    final busy = _step != null;
    final note = TextStyle(fontSize: 12.5, height: 1.5, color: t.muted);
    final survey = _survey;
    final batch = _batch;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SubpageBar(title: '演员头像'),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 32),
                    children: [
                      Text(
                        '找出没有头像、或者头像是取不到的外部网址的演员，用 Gfriends 头像库补上。'
                        '只改 Emby 里的演员图片，不动 NAS 上的文件；补完可以撤回。',
                        style: note,
                      ),
                      if (_admin == false) ...[
                        const SizedBox(height: 10),
                        _Notice('当前账号不是 Emby 管理员：可以检查，但补头像要用管理员账号登录。'),
                      ],
                      const SizedBox(height: 16),
                      TextField(
                        controller: _proxy,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: '代理',
                          hintText: '比如 127.0.0.1:7897，不用写 http://；和导入刮削共用',
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Gfriends 在 GitHub 上，国内一般要走代理。Emby 始终直连。',
                        style: note,
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: busy ? null : _check,
                            child: Text(survey == null ? '检查' : '重新检查'),
                          ),
                        ],
                      ),
                      if (busy) ...[
                        const SizedBox(height: 16),
                        Text(
                          _total > 0 ? '$_step  $_done / $_total' : '$_step…',
                          style: TextStyle(color: t.ink, fontFeatures: tabular),
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: _total > 0 ? _done / _total : null,
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _Notice(_error!),
                      ],
                      if (_run != null) ...[
                        const SizedBox(height: 16),
                        _RunPanel(title: _runTitle, run: _run!),
                      ],
                      if (survey != null) ...[
                        const SizedBox(height: 20),
                        _Summary(survey: survey),
                        const SizedBox(height: 12),
                        if (survey.fixable.isNotEmpty && _admin != false)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => _apply(survey.fixable),
                                child: Text('补全 ${survey.fixable.length} 位'),
                              ),
                              if (survey.fixable.length > _trialCount)
                                OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () => _apply(
                                          survey.fixable
                                              .take(_trialCount)
                                              .toList(),
                                        ),
                                  child: const Text('先补前 $_trialCount 位试试'),
                                ),
                            ],
                          ),
                        const SizedBox(height: 16),
                        for (final a in survey.needsFix.take(_listLimit))
                          _ActorRow(actor: a),
                        if (survey.needsFix.length > _listLimit)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '还有 ${survey.needsFix.length - _listLimit} 位没列出',
                              style: note,
                            ),
                          ),
                      ],
                      if (batch != null) ...[
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '上次补头像：${_time(batch.time)}，${batch.uploadedCount} 位',
                                style: note,
                              ),
                            ),
                            TextButton(
                              onPressed: busy || _admin == false
                                  ? null
                                  : () => _undo(batch),
                              child: const Text('撤回'),
                            ),
                          ],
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

String _time(DateTime d) =>
    '${formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class _Notice extends StatelessWidget {
  const _Notice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.sunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.line),
      ),
      child: Text(text, style: TextStyle(fontSize: 13, color: t.ink)),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.survey});

  final AvatarSurvey survey;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final style = TextStyle(fontSize: 13, color: t.ink2, fontFeatures: tabular);
    final todo = survey.needsFix.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '演员 ${survey.actors.length} 位：需要补 $todo 位，Gfriends 能找到 ${survey.fixable.length} 位',
          style: TextStyle(color: t.ink, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (final s in AvatarState.values)
          Text('${s.label}：${survey.count(s)} 位', style: style),
      ],
    );
  }
}

class _ActorRow extends StatelessWidget {
  const _ActorRow({required this.actor});

  final AvatarActor actor;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final muted = TextStyle(
      fontSize: 12,
      color: t.muted,
      fontFeatures: tabular,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              actor.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.ink),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '${actor.works} 部 · ${actor.state.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(
              actor.gfriends == null ? '找不到' : '能补',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 12,
                color: actor.gfriends == null ? t.muted : t.ink,
                fontWeight: actor.gfriends == null
                    ? FontWeight.w400
                    : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RunPanel extends StatelessWidget {
  const _RunPanel({required this.title, required this.run});

  final String title;
  final AvatarRun run;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final problems = [...run.failed, ...run.skipped];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title${problems.isEmpty ? '' : '，${problems.length} 位没成功'}',
            style: TextStyle(color: t.ink, fontWeight: FontWeight.w600),
          ),
          for (final p in problems.take(30))
            Text(p, style: TextStyle(fontSize: 12, color: t.ink2)),
          if (problems.length > 30)
            Text(
              '……还有 ${problems.length - 30} 条',
              style: TextStyle(fontSize: 12, color: t.muted),
            ),
        ],
      ),
    );
  }
}
