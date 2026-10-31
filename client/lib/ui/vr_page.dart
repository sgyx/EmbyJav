import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import '../library/work.dart';
import '../platform.dart';
import 'app_shell.dart';
import 'fast_scroller.dart';
import 'library_browser_page.dart';
import 'widgets.dart';

/// VR 专区：只列 VR 作品，大横版封面。筛选只留演员、未看，排序默认最近入库（P3 设计）。
/// Quest 上这是默认首页，点进详情后「在 EmbyJav VR 播放」。
class VrPage extends StatefulWidget {
  const VrPage({super.key, required this.services});

  final AppServices services;

  @override
  State<VrPage> createState() => _VrPageState();
}

class _VrPageState extends State<VrPage> {
  WorkQuery _q = const WorkQuery(flags: {WorkFlag.vr});

  LibraryRepository get _repo => widget.services.repo;

  void _sort(WorkSort sort) => setState(() {
    _q = _q.copyWith(
      sort: sort,
      descending: sort == _q.sort ? !_q.descending : true,
    );
  });

  String _caption(Work w) => [
    if (w.actors.isNotEmpty) w.actors.join('、'),
    if (w.isMultiPart && w.item.childCount != null) '${w.item.childCount} 段',
    if (w.watched) '看过',
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final works = _repo.query(_q);
    final vrAll = _repo.query(const WorkQuery(flags: {WorkFlag.vr}));
    final unwatched = _q.flags.contains(WorkFlag.unwatched);
    final pad = pagePadding(context) - 6;
    // Quest 上的窗口宽、离得远，卡片放大一档
    final extent = AppPlatform.isQuest ? 440.0 : 380.0;

    return PageScaffold(
      title: 'VR',
      subtitle: '${vrAll.length} 部',
      onSearch: () => widget.services.openSearch(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterPanel(
            count: '${works.length} 部符合',
            filters: [
              Pill(
                label: '未看',
                selected: unwatched,
                onTap: () => setState(() {
                  final flags = {..._q.flags};
                  unwatched
                      ? flags.remove(WorkFlag.unwatched)
                      : flags.add(WorkFlag.unwatched);
                  _q = _q.copyWith(flags: flags);
                }),
              ),
              Pill(
                label: _q.actor ?? '演员',
                selected: _q.actor != null,
                trailingIcon: Icons.expand_more,
                onClear: _q.actor == null
                    ? null
                    : () => setState(() => _q = _q.copyWith(actor: () => null)),
                onTap: () async {
                  final options = <String, int>{};
                  for (final w in vrAll) {
                    for (final a in w.actors) {
                      options[a] = (options[a] ?? 0) + 1;
                    }
                  }
                  final picked = await pickOption(
                    context,
                    title: '演员',
                    options:
                        options.entries.map((e) => (e.key, e.value)).toList()
                          ..sort((a, b) => b.$2.compareTo(a.$2)),
                  );
                  if (picked != null) {
                    setState(
                      () => _q = _q.copyWith(
                        actor: () => picked.isEmpty ? null : picked,
                      ),
                    );
                  }
                },
              ),
            ],
            sort: SortButtons(
              values: const [WorkSort.dateAdded, WorkSort.releaseDate],
              label: (v) => v.label,
              current: _q.sort,
              descending: _q.descending,
              onTap: _sort,
            ),
          ),
          Expanded(
            child: works.isEmpty
                ? const EmptyHint(
                    icon: Icons.view_in_ar_outlined,
                    text: '没有符合条件的 VR 作品',
                  )
                : FastScroller(
                    builder: (context, controller) => GridView.builder(
                      controller: controller,
                      padding: EdgeInsets.fromLTRB(pad, 4, pad, 24),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: extent,
                        childAspectRatio: 1.22,
                        crossAxisSpacing: 4,
                        mainAxisSpacing: 6,
                      ),
                      itemCount: works.length,
                      itemBuilder: (_, i) => WideCard(
                        work: works[i],
                        client: widget.services.client,
                        subtitle: _caption(works[i]),
                        onTap: () async {
                          await widget.services.openWork(context, works[i]);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
