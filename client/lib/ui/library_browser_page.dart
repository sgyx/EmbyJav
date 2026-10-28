import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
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

  @override
  Widget build(BuildContext context) {
    final query = _q.copyWith(flags: {..._q.flags, ...widget.fixed});
    final works = _repo.query(query);
    final flags = WorkFlag.values.where((f) => !widget.fixed.contains(f));

    Widget dropdown(
      String label,
      String? value,
      VoidCallback onTap,
      VoidCallback onClear,
    ) => InputChip(
      label: Text(value ?? label),
      selected: value != null,
      onPressed: onTap,
      onDeleted: value == null ? null : onClear,
      avatar: value == null
          ? const Icon(Icons.arrow_drop_down, size: 18)
          : null,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.title}  ${works.length}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: '搜索',
            onPressed: () => widget.services.openSearch(context),
          ),
          PopupMenuButton<WorkSort>(
            tooltip: '排序',
            icon: const Icon(Icons.sort),
            onSelected: (sort) => setState(() {
              _q = _q.copyWith(
                sort: sort,
                descending: sort == _q.sort ? !_q.descending : true,
              );
            }),
            itemBuilder: (_) => [
              for (final sort in WorkSort.values)
                CheckedPopupMenuItem(
                  value: sort,
                  checked: sort == _q.sort,
                  child: Text(
                    '${sort.label}${sort == _q.sort ? (_q.descending ? ' ↓' : ' ↑') : ''}',
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final f in flags)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(f.label),
                      selected: _q.flags.contains(f),
                      onSelected: (_) => _toggle(f),
                    ),
                  ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: dropdown(
                    '演员',
                    _q.actor,
                    () => _pick(
                      title: '演员',
                      options: _repo.actorOptions(),
                      onPicked: (v) =>
                          setState(() => _q = _q.copyWith(actor: () => v)),
                    ),
                    () => setState(() => _q = _q.copyWith(actor: () => null)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: dropdown(
                    '厂牌',
                    _q.studio,
                    () => _pick(
                      title: '厂牌',
                      options: _repo.studioOptions(),
                      onPicked: (v) =>
                          setState(() => _q = _q.copyWith(studio: () => v)),
                    ),
                    () => setState(() => _q = _q.copyWith(studio: () => null)),
                  ),
                ),
                dropdown(
                  '年份',
                  _q.year?.toString(),
                  () => _pick(
                    title: '年份',
                    options: [for (final y in _repo.yearOptions()) ('$y', 0)],
                    onPicked: (v) => setState(
                      () => _q = _q.copyWith(
                        year: () => v == null ? null : int.parse(v),
                      ),
                    ),
                  ),
                  () => setState(() => _q = _q.copyWith(year: () => null)),
                ),
              ],
            ),
          ),
          Expanded(
            child: works.isEmpty
                ? const Center(child: Text('没有符合条件的作品'))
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
