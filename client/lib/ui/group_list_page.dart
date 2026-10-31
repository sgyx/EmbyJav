import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
import 'fast_scroller.dart';
import 'widgets.dart';

enum _GroupSort {
  count('作品数'),
  recent('最近入库'),
  name('名称');

  const _GroupSort(this.label);
  final String label;
}

/// 厂牌、系列列表：每个是一张并排三张海报的卡片。系列要逐个读合集，所以数据是异步给的。
class GroupListPage extends StatefulWidget {
  const GroupListPage({
    super.key,
    required this.services,
    required this.title,
    required this.load,
    required this.onOpen,
    this.loadingText = '读取中',
  });

  final AppServices services;
  final String title;
  final Future<List<WorkGroup>> Function() load;
  final void Function(BuildContext context, WorkGroup group) onOpen;
  final String loadingText;

  @override
  State<GroupListPage> createState() => _GroupListPageState();
}

class _GroupListPageState extends State<GroupListPage> {
  List<WorkGroup>? _groups;
  Object? _error;
  _GroupSort _sort = _GroupSort.count;
  bool _descending = true;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final groups = await widget.load();
      if (mounted) setState(() => _groups = groups);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _setSort(_GroupSort s) => setState(() {
    _descending = s == _sort ? !_descending : s != _GroupSort.name;
    _sort = s;
  });

  @override
  Widget build(BuildContext context) {
    final all = _groups;
    return PageScaffold(
      title: widget.title,
      subtitle: all == null ? null : '${all.length} 个',
      onSearch: () => widget.services.openSearch(context),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmptyHint(icon: Icons.cloud_off_outlined, text: '$_error'),
                  OutlinedButton(onPressed: _load, child: const Text('重试')),
                ],
              ),
            )
          : all == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(height: 12),
                  Text(widget.loadingText),
                ],
              ),
            )
          : _list(context, all),
    );
  }

  Widget _list(BuildContext context, List<WorkGroup> all) {
    final f = _filter.trim().toLowerCase();
    final groups = [
      for (final g in all)
        if (f.isEmpty || g.name.toLowerCase().contains(f)) g,
    ];
    DateTime latest(WorkGroup g) =>
        g.works.firstOrNull?.dateAdded ?? DateTime(0);
    int compare(WorkGroup a, WorkGroup b) => switch (_sort) {
      _GroupSort.count => a.works.length.compareTo(b.works.length),
      _GroupSort.recent => latest(a).compareTo(latest(b)),
      _GroupSort.name => a.name.compareTo(b.name),
    };
    groups.sort((a, b) => _descending ? compare(b, a) : compare(a, b));
    final pad = pagePadding(context) - 6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterPanel(
          filters: [
            InlineSearchField(
              hint: '按名称过滤',
              onChanged: (v) => setState(() => _filter = v),
            ),
          ],
          count: '${groups.length} 个',
          sort: SortButtons(
            values: _GroupSort.values,
            label: (v) => v.label,
            current: _sort,
            descending: _descending,
            onTap: _setSort,
          ),
        ),
        Expanded(
          child: groups.isEmpty
              ? const EmptyHint(icon: Icons.search_off, text: '没有找到')
              : FastScroller(
                  builder: (context, controller) => GridView.builder(
                    controller: controller,
                    padding: EdgeInsets.fromLTRB(pad, 4, pad, 24),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 300,
                          childAspectRatio: 1.42,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 6,
                        ),
                    itemCount: groups.length,
                    itemBuilder: (_, i) => GroupTile(
                      name: groups[i].name,
                      works: groups[i].works,
                      client: widget.services.client,
                      onTap: () => widget.onOpen(context, groups[i]),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
