import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
import 'vr_page.dart';
import 'widgets.dart';

/// 片库浏览：快速筛选、演员 / 厂牌 / 标签 / 年份筛选、排序。VR 专区也用它（固定 VR 筛选）。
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
  WorkQuery _query = const WorkQuery();

  LibraryRepository get _repo => widget.services.repo;

  /// 切到别的标签页时这个页面会被拆掉，筛选和排序存进所在路由的 PageStorage，切回来接着用
  /// （以前每次切回来都重置成默认）。只在内存里，重启 App 回到默认。
  String get _storageId => 'library-query:${widget.title}';

  WorkQuery get _q => _query;
  set _q(WorkQuery q) {
    _query = q;
    PageStorage.maybeOf(context)
        ?.writeState(context, q, identifier: _storageId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final saved = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _storageId);
    if (saved is WorkQuery) _query = saved;
  }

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
    final picked = await pickOption(context, title: title, options: options);
    if (picked != null) onPicked(picked.isEmpty ? null : picked);
  }

  /// 下拉胶囊：点开带搜索的候选弹层，选中后显示值和清除按钮。
  Widget _dropdown({
    required String label,
    required String? value,
    required List<(String, int)> Function() options,
    required WorkQuery Function(String?) set,
  }) => Pill(
    label: value ?? label,
    selected: value != null,
    trailingIcon: Icons.expand_more,
    onClear: value == null ? null : () => setState(() => _q = set(null)),
    onTap: () => _pick(
      title: label,
      options: options(),
      onPicked: (v) => setState(() => _q = set(v)),
    ),
  );

  void _sort(WorkSort sort) => setState(() {
    _q = _q.copyWith(
      sort: sort,
      descending: sort == _q.sort ? !_q.descending : true,
    );
  });

  @override
  Widget build(BuildContext context) {
    final query = _q.copyWith(flags: {..._q.flags, ...widget.fixed});
    final works = _repo.query(query);
    final flags = WorkFlag.values.where((f) => !widget.fixed.contains(f));

    return PageScaffold(
      title: widget.title,
      subtitle: '${works.length} 部',
      onSearch: () => widget.services.openSearch(context),
      // 手机底部标签放不下厂牌、系列、VR，从这里进
      titleTrailing: widget.fixed.isEmpty && !useWideLayout(context)
          ? Wrap(
              spacing: 6,
              children: [
                Pill(
                  label: '厂牌',
                  onTap: () => widget.services.openStudiosPage(context),
                ),
                Pill(
                  label: '系列',
                  onTap: () => widget.services.openSeriesPage(context),
                ),
                Pill(
                  label: 'VR',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => VrPage(services: widget.services),
                    ),
                  ),
                ),
              ],
            )
          : null,
      // 往下滑整个顶部收起，往上滑一点筛选区就回来
      floating: FilterPanel(
        count: '${works.length} 部符合',
        filters: [
          for (final f in flags)
            Pill(
              label: f.label,
              selected: _q.flags.contains(f),
              onTap: () => _toggle(f),
            ),
          const FilterDivider(),
          _dropdown(
            label: '演员',
            value: _q.actor,
            options: _repo.actorOptions,
            set: (v) => _q.copyWith(actor: () => v),
          ),
          _dropdown(
            label: '厂牌',
            value: _q.studio,
            options: _repo.studioOptions,
            set: (v) => _q.copyWith(studio: () => v),
          ),
          _dropdown(
            label: '标签',
            value: _q.tag,
            options: _repo.tagOptions,
            set: (v) => _q.copyWith(tag: () => v),
          ),
          _dropdown(
            label: '年份',
            value: _q.year?.toString(),
            options: () => [for (final y in _repo.yearOptions()) ('$y', 0)],
            set: (v) =>
                _q.copyWith(year: () => v == null ? null : int.parse(v)),
          ),
        ],
        sort: SortButtons(
          values: WorkSort.values,
          label: (s) => s.label,
          current: _q.sort,
          descending: _q.descending,
          onTap: _sort,
        ),
      ),
      slivers: [
        if (works.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyHint(
              icon: Icons.filter_alt_off_outlined,
              text: '没有符合条件的作品',
            ),
          )
        else
          WorkSliverGrid(
            works: works,
            client: widget.services.client,
            onOpen: (w) async {
              await widget.services.openWork(context, w);
              if (mounted) setState(() {});
            },
          ),
      ],
    );
  }
}

/// 弹出筛选候选；返回选中的值，空字符串表示清除，null 表示取消。
Future<String?> pickOption(
  BuildContext context, {
  required String title,
  required List<(String, int)> options,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  builder: (_) => OptionSheet(title: title, options: options),
);

/// 筛选候选列表，带搜索框。
class OptionSheet extends StatefulWidget {
  const OptionSheet({super.key, required this.title, required this.options});

  final String title;
  final List<(String, int)> options;

  @override
  State<OptionSheet> createState() => OptionSheetState();
}

class OptionSheetState extends State<OptionSheet> {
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
