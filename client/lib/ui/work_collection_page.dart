import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'fast_scroller.dart';
import 'theme.dart';
import 'widgets.dart';

/// 一组作品的页面：演员、厂牌、系列共用。页头可以自定义（演员页放头像和常合作演员），
/// 下面是筛选区和作品网格，页头跟着网格一起滚。
class WorkCollectionPage extends StatefulWidget {
  const WorkCollectionPage({
    super.key,
    required this.services,
    required this.title,
    required this.works,
    this.subtitle,
    this.header,
  });

  final AppServices services;
  final String title;
  final String? subtitle;
  final List<Work> works;

  /// 自定义页头；不给时显示大标题和 [subtitle]。
  final Widget? header;

  @override
  State<WorkCollectionPage> createState() => _WorkCollectionPageState();
}

class _WorkCollectionPageState extends State<WorkCollectionPage> {
  /// 演员页默认按发行日期排（P3 设计），新片在前。
  WorkQuery _q = const WorkQuery(sort: WorkSort.releaseDate);

  void _toggle(WorkFlag f) {
    final flags = {..._q.flags};
    flags.contains(f) ? flags.remove(f) : flags.add(f);
    setState(() => _q = _q.copyWith(flags: flags));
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
    final pad = pagePadding(context);
    final s = widget.services;
    final works = s.repo.query(_q, from: widget.works);
    final hasVr = widget.works.any((w) => w.isVr);
    final flags = [
      WorkFlag.unwatched,
      WorkFlag.inProgress,
      WorkFlag.chineseSub,
      if (hasVr) WorkFlag.vr,
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SubpageBar(),
            Expanded(
              child: FastScroller(
                builder: (context, controller) => CustomScrollView(
                  controller: controller,
                  slivers: [
                    SliverToBoxAdapter(
                      child:
                          widget.header ??
                          Padding(
                            padding: EdgeInsets.fromLTRB(pad, 18, pad, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium,
                                ),
                                if (widget.subtitle != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.subtitle!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: t.muted,
                                      fontFeatures: tabular,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                    ),
                    SliverToBoxAdapter(
                      child: FilterPanel(
                        count: '${works.length} 部符合',
                        filters: [
                          for (final f in flags)
                            Pill(
                              label: f.label,
                              selected: _q.flags.contains(f),
                              onTap: () => _toggle(f),
                            ),
                        ],
                        sort: SortButtons(
                          values: WorkSort.values,
                          label: (v) => v.label,
                          current: _q.sort,
                          descending: _q.descending,
                          onTap: _sort,
                        ),
                      ),
                    ),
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
                        client: s.client,
                        onOpen: (w) async {
                          await s.openWork(context, w);
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
