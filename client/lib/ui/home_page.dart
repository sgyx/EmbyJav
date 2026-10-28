import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'widgets.dart';

/// 首页：继续观看、最近入库、常看演员、VR 新入库。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.services,
    required this.onShowAll,
    required this.onSettings,
  });

  final AppServices services;
  final void Function(WorkQuery) onShowAll;
  final VoidCallback onSettings;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<ResumeEntry>? _resume;
  String? _resumeError;

  @override
  void initState() {
    super.initState();
    _loadResume();
  }

  Future<void> _loadResume() async {
    try {
      final resume = await widget.services.repo.resume();
      if (mounted) setState(() => _resume = resume);
    } catch (e) {
      if (mounted) setState(() => _resumeError = '$e');
    }
  }

  Future<void> _open(Work work) async {
    await widget.services.openWork(context, work);
    _loadResume();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final repo = s.repo;
    final recent = repo.recentlyAdded(limit: 18, vr: false);
    final vr = repo.recentlyAdded(limit: 12, vr: true);
    final actors = repo.topActors(limit: 14);
    final narrow = MediaQuery.sizeOf(context).width < navBreakpoint;

    return Scaffold(
      appBar: AppBar(
        title: const Text('首页'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: '搜索',
            onPressed: () => s.openSearch(context),
          ),
          if (narrow)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: '设置',
              onPressed: widget.onSettings,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadResume,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Section(
              title: '继续观看',
              trailing: _resume == null ? null : '${_resume!.length} 部',
              child: _resume == null
                  ? SizedBox(
                      height: 60,
                      child: Center(
                        child: _resumeError != null
                            ? Text(_resumeError!)
                            : const CircularProgressIndicator(),
                      ),
                    )
                  : _resume!.isEmpty
                  ? const Text('没有看到一半的作品')
                  : CardRow(
                      height: 170,
                      itemWidth: 210,
                      children: [
                        for (final e in _resume!)
                          WideCard(
                            work: e.work,
                            client: s.client,
                            subtitle: resumeSubtitle(e),
                            progress: e.progress,
                            onTap: () => _open(e.work),
                          ),
                      ],
                    ),
            ),
            Section(
              title: '最近入库',
              onMore: () => widget.onShowAll(const WorkQuery()),
              child: CardRow(
                height: 250,
                itemWidth: 140,
                children: [
                  for (final w in recent)
                    PosterCard(
                      work: w,
                      client: s.client,
                      onTap: () => _open(w),
                    ),
                ],
              ),
            ),
            Section(
              title: '常看演员',
              trailing: '按观看次数和作品数',
              child: CardRow(
                height: 96,
                itemWidth: 72,
                children: [
                  for (final a in actors)
                    Column(
                      children: [
                        PersonAvatar(
                          person: a.person,
                          client: s.client,
                          radius: 26,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          a.person.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '${a.works} 部',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Section(
              title: 'VR 新入库',
              onMore: () =>
                  widget.onShowAll(const WorkQuery(flags: {WorkFlag.vr})),
              child: CardRow(
                height: 170,
                itemWidth: 210,
                children: [
                  for (final w in vr)
                    WideCard(
                      work: w,
                      client: s.client,
                      subtitle: w.isMultiPart
                          ? '${w.item.childCount ?? '-'} 段'
                          : w.actors.join('、'),
                      onTap: () => _open(w),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
