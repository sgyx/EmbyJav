import 'package:flutter/material.dart';

import '../library/wants.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'wants_actions.dart';
import 'widgets.dart';

/// 想要：订阅演员的新片（Windows 版点「检查新片」查）和手动加的番号。
/// 数据存在 Emby 里，手机、Mac、Windows 看到的是同一份；下载还是用户自己用迅雷，导入后自动标为已入库。
class WantsPage extends StatefulWidget {
  const WantsPage({super.key, required this.services});

  final AppServices services;

  @override
  State<WantsPage> createState() => _WantsPageState();
}

class _WantsPageState extends State<WantsPage> {
  WantStatus _tab = WantStatus.want;
  String? _step;
  String? _message;
  String? _error;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _open();
  }

  /// 进页面：读最新的、和片库对一遍、清掉红点。
  Future<void> _open() async {
    setState(() => _error = null);
    try {
      await s.wants.reconcile(s.repo.codeKeys());
      await s.wants.markAllSeen();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _check() async {
    setState(() {
      _step = '正在检查新片';
      _message = null;
      _error = null;
    });
    try {
      final summary = await checkNewReleases(
        s,
        onProgress: (p) => mounted ? setState(() => _step = '正在检查：$p') : null,
      );
      if (mounted) setState(() => _message = summary);
      // 刚加进来的这次已经看到了，不用再亮红点
      await s.wants.markAllSeen();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  Future<void> _change(String code, WantStatus status) async {
    try {
      await s.wants.update((d) {
        final i = d.byCode(code);
        if (i == null) return false;
        i
          ..status = status
          ..changed = DateTime.now();
        return true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _remove(String code) async {
    try {
      await s.wants.update((d) {
        final before = d.items.length;
        d.items.removeWhere((i) => codeKey(i.code) == codeKey(code));
        return d.items.length != before;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _addManual() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('手动添加'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '番号',
            hintText: '比如 SSIS-001',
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
            child: const Text('添加'),
          ),
        ],
      ),
    );
    controller.dispose();
    final c = code?.trim() ?? '';
    if (c.isEmpty || !mounted) return;
    if (s.repo.codeKeys().contains(codeKey(c))) {
      setState(() => _message = '${c.toUpperCase()} 片库里已经有了');
      return;
    }
    try {
      await s.wants.update((d) {
        WantsRules.addManual(d, code: c);
        return true;
      });
      if (mounted) {
        setState(() {
          _tab = WantStatus.want;
          _message = '已加入 ${c.toUpperCase()}';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _manageSubs(WantsData d) => showDialog<void>(
    context: context,
    builder: (_) => _SubsDialog(services: s),
  );

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final busy = _step != null;
    return ValueListenableBuilder<WantsData?>(
      valueListenable: s.wants.data,
      builder: (context, d, _) {
        final items = d?.withStatus(_tab) ?? const <WantItem>[];
        final wantCount = d?.withStatus(WantStatus.want).length ?? 0;
        final lastChecked = d?.subs
            .map((x) => x.lastChecked)
            .whereType<DateTime>()
            .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
        return PageScaffold(
          title: '想要',
          subtitle: d == null ? null : '$wantCount 部',
          body: ListView(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canCheckReleases)
                    FilledButton.icon(
                      icon: const Icon(Icons.travel_explore, size: 18),
                      label: const Text('检查新片'),
                      onPressed: busy || d == null ? null : _check,
                    ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('手动添加'),
                    onPressed: busy || d == null ? null : _addManual,
                  ),
                  if (d != null)
                    TextButton(
                      onPressed: () => _manageSubs(d),
                      child: Text('订阅 ${d.subs.length} 位演员'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                [
                  if (lastChecked != null)
                    '上次检查 ${formatDate(lastChecked)}'
                        ' ${lastChecked.hour.toString().padLeft(2, '0')}:${lastChecked.minute.toString().padLeft(2, '0')}',
                  canCheckReleases
                      ? '订阅演员的新片点「检查新片」查，下载后导入会自动标为已入库'
                      : '检查新片要在 Windows 版里点；这里和 Windows 版看到的是同一份清单',
                ].join(' · '),
                style: TextStyle(fontSize: 12.5, height: 1.5, color: t.muted),
              ),
              if (busy) ...[
                const SizedBox(height: 10),
                Text('$_step…', style: TextStyle(color: t.ink)),
                const SizedBox(height: 6),
                const LinearProgressIndicator(),
              ],
              if (_message != null) ...[
                const SizedBox(height: 10),
                Text(_message!, style: TextStyle(color: t.ink, height: 1.5)),
              ],
              if (_error != null || s.wants.error.value != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error ?? s.wants.error.value!,
                  style: TextStyle(color: t.ink, height: 1.5),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final st in WantStatus.values)
                    Pill(
                      label: '${st.label} ${d?.withStatus(st).length ?? 0}',
                      selected: _tab == st,
                      onTap: () => setState(() => _tab = st),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (d == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (items.isEmpty)
                EmptyHint(
                  icon: Icons.favorite_border,
                  text: switch (_tab) {
                    WantStatus.want => '想要清单是空的。\n在演员页点「订阅新片」，或者手动添加番号',
                    WantStatus.have => '还没有入库的',
                    WantStatus.dismissed => '没有不要的',
                  },
                )
              else
                for (final i in items)
                  WantRow(
                    code: i.code,
                    title: i.title,
                    meta: [
                      if (i.date.isNotEmpty) i.date,
                      if (i.actors.isNotEmpty) i.actors.join('、'),
                      if (i.source.isNotEmpty) '订阅' else '手动',
                    ].join(' · '),
                    cover: i.cover,
                    proxy: s.imports.settings.value.proxy,
                    dimmed: i.status != WantStatus.want,
                    // 有详情页开详情页，手动加的（没有地址）开 JavDB 搜索
                    onOpen: () => openWorkWeb(
                      context,
                      workWebLinks(
                        i.code,
                        i.url,
                        s.imports.settings.value,
                      ).first.$2,
                    ),
                    trailing: _ItemActions(
                      item: i,
                      links: workWebLinks(
                        i.code,
                        i.url,
                        s.imports.settings.value,
                      ),
                      enabled: !busy,
                      onChange: (st) => _change(i.code, st),
                      onRemove: () => _remove(i.code),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _ItemActions extends StatelessWidget {
  const _ItemActions({
    required this.item,
    required this.links,
    required this.enabled,
    required this.onChange,
    required this.onRemove,
  });

  final WantItem item;

  /// 能打开的网页：（菜单文字, 地址）。
  final List<(String, String)> links;
  final bool enabled;
  final ValueChanged<WantStatus> onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    enabled: enabled,
    tooltip: '更多',
    icon: const Icon(Icons.more_horiz),
    onSelected: (v) => switch (v) {
      'dismiss' => onChange(WantStatus.dismissed),
      'want' => onChange(WantStatus.want),
      'remove' => onRemove(),
      _ => openWorkWeb(context, v),
    },
    itemBuilder: (_) => [
      for (final (label, url) in links)
        PopupMenuItem(value: url, child: Text(label)),
      const PopupMenuDivider(),
      if (item.status == WantStatus.want)
        const PopupMenuItem(value: 'dismiss', child: Text('不要了')),
      if (item.status != WantStatus.want)
        const PopupMenuItem(value: 'want', child: Text('放回想要')),
      // 「不要了」会一直记着，检查新片时不再加回来；删除记录则以后可能再被加回来
      const PopupMenuItem(value: 'remove', child: Text('删除记录')),
    ],
  );
}

/// 管理订阅：列出订阅的演员、上次检查的问题，可以取消订阅。
class _SubsDialog extends StatelessWidget {
  const _SubsDialog({required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return AlertDialog(
      title: const Text('订阅的演员'),
      content: SizedBox(
        width: 460,
        child: ValueListenableBuilder<WantsData?>(
          valueListenable: services.wants.data,
          builder: (context, d, _) {
            final subs = d?.subs ?? const <Subscription>[];
            if (subs.isEmpty) {
              return const Text('还没有订阅。打开演员页，点名字旁边的「订阅新片」。');
            }
            return ListView(
              shrinkWrap: true,
              children: [
                for (final sub in subs)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(sub.name),
                    subtitle: Text(
                      [
                        '${sub.since} 以后的新片',
                        if (sub.lastError.isNotEmpty) sub.lastError,
                        if (sub.note.isNotEmpty) sub.note,
                      ].join('\n'),
                      style: TextStyle(fontSize: 12, color: t.muted),
                    ),
                    trailing: TextButton(
                      onPressed: () => services.wants.update((d) {
                        WantsRules.unsubscribe(d, sub.name);
                        return true;
                      }),
                      child: const Text('取消订阅'),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
