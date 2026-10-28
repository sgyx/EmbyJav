import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 片库浏览：快速筛选、演员 / 厂牌 / 年份筛选、排序。VR 专区也用它（固定 VR 筛选）。
class LibraryBrowserPage extends StatefulWidget {
  const LibraryBrowserPage({
    super.key,
    required this.services,
    required this.title,
    this.fixed = const {},
  });

  final AppServices services;
  final String title;

  /// 固定生效、不显示开关的筛选（VR 专区固定 VR）。
  final Set<WorkFlag> fixed;

  @override
  State<LibraryBrowserPage> createState() => _LibraryBrowserPageState();
}

class _LibraryBrowserPageState extends State<LibraryBrowserPage> {
  WorkQuery _q = const WorkQuery();

  LibraryRepository get _repo => widget.services.repo;

  void _toggle(WorkFlag f) {
    final flags = {..._q.flags};
    flags.contains(f) ? flags.remove(f) : flags.add(f);
    setState(() => _q = _q.copyWith(flags: flags));
  }

  Future<void> _pick({
    required String title,
    required List<(String, int)> options,
    required void Function(String?) onPicked,
  }) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _OptionSheet(title: title, options: options),
    );
    if (picked != null) onPicked(picked.isEmpty ? null : picked);
  }

  void _sort(WorkSort sort) => setState(() {
    _q = _q.copyWith(
      sort: sort,
      descending: sort == _q.sort ? !_q.descending : true,
    );
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final query = _q.copyWith(flags: {..._q.flags, ...widget.fixed});
    final works = _repo.query(query);
    final flags = WorkFlag.values.where((f) => !widget.fixed.contains(f));
    final pad = pagePadding(context);

    return PageScaffold(
      title: widget.title,
      subtitle: '${works.length} 部',
      onSearch: () => widget.services.openSearch(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 筛选区：一个圆角容器，上排是开关和下拉，下排是数量和排序。用一层底色区分，不再套框
          Container(
            margin: EdgeInsets.fromLTRB(pad, 0, pad, 10),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
              border: Border.all(color: t.lineSoft),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in flags)
                      Pill(
                        label: f.label,
                        selected: _q.flags.contains(f),
                        onTap: () => _toggle(f),
                      ),
                    Container(width: 1, height: 30, color: t.line),
                    Pill(
                      label: _q.actor ?? '演员',
                      selected: _q.actor != null,
                      trailingIcon: Icons.expand_more,
                      onClear: _q.actor == null
                          ? null
                          : () => setState(
                              () => _q = _q.copyWith(actor: () => null),
                            ),
                      onTap: () => _pick(
                        title: '演员',
                        options: _repo.actorOptions(),
                        onPicked: (v) =>
                            setState(() => _q = _q.copyWith(actor: () => v)),
                      ),
                    ),
                    Pill(
                      label: _q.studio ?? '厂牌',
                      selected: _q.studio != null,
                      trailingIcon: Icons.expand_more,
                      onClear: _q.studio == null
                          ? null
                          : () => setState(
                              () => _q = _q.copyWith(studio: () => null),
                            ),
                      onTap: () => _pick(
                        title: '厂牌',
                        options: _repo.studioOptions(),
                        onPicked: (v) =>
                            setState(() => _q = _q.copyWith(studio: () => v)),
                      ),
                    ),
                    Pill(
                      label: _q.year?.toString() ?? '年份',
                      selected: _q.year != null,
                      trailingIcon: Icons.expand_more,
                      onClear: _q.year == null
                          ? null
                          : () => setState(
                              () => _q = _q.copyWith(year: () => null),
                            ),
                      onTap: () => _pick(
                        title: '年份',
                        options: [
                          for (final y in _repo.yearOptions()) ('$y', 0),
                        ],
                        onPicked: (v) => setState(
                          () => _q = _q.copyWith(
                            year: () => v == null ? null : int.parse(v),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '${works.length} 部符合',
                      style: TextStyle(
                        fontSize: 12,
                        color: t.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                    const Spacer(),
                    Flexible(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Row(
                          children: [
                            for (final sort in WorkSort.values)
                              TextButton(
                                onPressed: () => _sort(sort),
                                style: TextButton.styleFrom(
                                  foregroundColor: sort == _q.sort
                                      ? t.ink
                                      : t.muted,
                                  textStyle: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: sort == _q.sort
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(0, 32),
                                ),
                                child: Text(
                                  '${sort.label}${sort == _q.sort ? (_q.descending ? ' ↓' : ' ↑') : ''}',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: works.isEmpty
                ? Center(
                    child: Text('没有符合条件的作品', style: TextStyle(color: t.muted)),
                  )
                : WorkGrid(
                    works: works,
                    client: widget.services.client,
                    onOpen: (w) async {
                      await widget.services.openWork(context, w);
                      if (mounted) setState(() {});
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 筛选候选列表，带搜索框。
class _OptionSheet extends StatefulWidget {
  const _OptionSheet({required this.title, required this.options});

  final String title;
  final List<(String, int)> options;

  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final options = widget.options
        .where((o) => o.$1.toLowerCase().contains(_filter.toLowerCase()))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  hintText: '筛选${widget.title}',
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: options.length,
                itemBuilder: (_, i) {
                  final (name, count) = options[i];
                  return ListTile(
                    title: Text(name),
                    trailing: count > 0 ? Text('$count') : null,
                    onTap: () => Navigator.pop(context, name),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
