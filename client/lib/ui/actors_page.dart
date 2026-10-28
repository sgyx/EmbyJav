import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import '../library/wants.dart';
import 'app_shell.dart';
import 'wants_actions.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work_collection_page.dart';

enum _ActorSort {
  works('作品数'),
  recent('最近入库'),
  name('名字');

  const _ActorSort(this.label);
  final String label;
}

/// 演员列表：头像网格，可按名字过滤、按作品数 / 最近入库 / 名字排序。
/// 数量那一行同时显示头像覆盖率（P3 设计决定第 5 条：缺头像的用 Gfriends 补）。
class ActorsPage extends StatefulWidget {
  const ActorsPage({super.key, required this.services});

  final AppServices services;

  @override
  State<ActorsPage> createState() => _ActorsPageState();
}

class _ActorsPageState extends State<ActorsPage> {
  _ActorSort _sort = _ActorSort.works;
  bool _descending = true;
  String _filter = '';

  void _setSort(_ActorSort s) => setState(() {
    _descending = s == _sort ? !_descending : s != _ActorSort.name;
    _sort = s;
  });

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final all = s.repo.actorStats();
    final withAvatar = all.where((a) => a.person.imageTag != null).length;
    final f = _filter.trim().toLowerCase();
    final actors = [
      for (final a in all)
        if (f.isEmpty || a.name.toLowerCase().contains(f)) a,
    ];
    int compare(ActorStat a, ActorStat b) => switch (_sort) {
      _ActorSort.works => a.works.compareTo(b.works),
      _ActorSort.recent => (a.lastAdded ?? DateTime(0)).compareTo(
        b.lastAdded ?? DateTime(0),
      ),
      _ActorSort.name => a.name.compareTo(b.name),
    };
    actors.sort((a, b) => _descending ? compare(b, a) : compare(a, b));
    final pad = pagePadding(context) - 6;

    return PageScaffold(
      title: '演员',
      subtitle: '${all.length} 位',
      onSearch: () => s.openSearch(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterPanel(
            filters: [
              InlineSearchField(
                hint: '按名字过滤',
                onChanged: (v) => setState(() => _filter = v),
              ),
            ],
            count: '${actors.length} 位 · 有头像 $withAvatar / ${all.length}',
            sort: SortButtons(
              values: _ActorSort.values,
              label: (v) => v.label,
              current: _sort,
              descending: _descending,
              onTap: _setSort,
            ),
          ),
          Expanded(
            child: actors.isEmpty
                ? const EmptyHint(
                    icon: Icons.person_search_outlined,
                    text: '没有找到这位演员',
                  )
                : GridView.builder(
                    padding: EdgeInsets.fromLTRB(pad, 4, pad, 24),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 136,
                          childAspectRatio: 0.74,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                    itemCount: actors.length,
                    itemBuilder: (_, i) => ActorTile(
                      stat: actors[i],
                      services: s,
                      onTap: () => s.openActor(context, actors[i].name),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 演员格子：圆形头像、名字、作品数。
class ActorTile extends StatelessWidget {
  const ActorTile({
    super.key,
    required this.stat,
    required this.services,
    required this.onTap,
    this.caption,
  });

  final ActorStat stat;
  final AppServices services;
  final VoidCallback onTap;

  /// 名字下面那行；不给时显示作品数和 VR 数。
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return HoverSurface(
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => Center(
                child: PersonAvatar(
                  person: stat.person,
                  client: services.client,
                  radius: (box.biggest.shortestSide / 2).clamp(16, 60),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            stat.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption ??
                '${stat.works} 部${stat.vr > 0 ? ' · VR ${stat.vr}' : ''}',
            maxLines: 1,
            style: TextStyle(
              fontSize: 11.5,
              color: t.muted,
              fontFeatures: tabular,
            ),
          ),
        ],
      ),
    );
  }
}

/// 演员页：头像、统计、订阅新片、常合作演员，下面是作品网格（默认按发行日期）。
/// 库外作品只在 Windows 版里能查（要用导入工具）。
Widget actorPage(AppServices s, String name) {
  final works = s.repo.query(WorkQuery(actor: name));
  return WorkCollectionPage(
    services: s,
    title: name,
    works: works,
    header: _ActorHeader(services: s, name: name),
  );
}

class _ActorHeader extends StatelessWidget {
  const _ActorHeader({required this.services, required this.name});

  final AppServices services;
  final String name;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final stat = services.repo.actor(name);
    final co = services.repo.coActors(name);
    final stats = [
      if (stat != null) '${stat.works} 部',
      if (stat != null && stat.vr > 0) 'VR ${stat.vr}',
      if (stat != null) '看过 ${stat.watched}',
      if (stat != null && stat.lastAdded != null)
        '最近入库 ${formatDate(stat.lastAdded)}',
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 18, pad, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (stat != null)
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: t.line),
                  ),
                  padding: const EdgeInsets.all(3),
                  child: PersonAvatar(
                    person: stat.person,
                    client: services.client,
                    radius: 40,
                  ),
                ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      name,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stats.join(' · '),
                      style: TextStyle(
                        fontSize: 13,
                        color: t.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _SubscribeRow(services: services, name: name),
                  ],
                ),
              ),
            ],
          ),
          if (co.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              '常合作演员',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: t.muted,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                // 格子自带 6px 悬停外圈，往左挪一点让头像和上面的文字对齐
                padding: EdgeInsets.zero,
                itemCount: co.length,
                separatorBuilder: (_, _) => const SizedBox(width: 2),
                itemBuilder: (_, i) {
                  final (other, together) = co[i];
                  return SizedBox(
                    width: 84,
                    child: ActorTile(
                      stat: other,
                      services: services,
                      caption: '合作 $together 部',
                      onTap: () => services.openActor(context, other.name),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 订阅新片（各设备都能点，存在 Emby 里）、库外作品（只在 Windows 版里有）。
class _SubscribeRow extends StatelessWidget {
  const _SubscribeRow({required this.services, required this.name});

  final AppServices services;
  final String name;

  Future<void> _toggle(BuildContext context, bool subscribed) async {
    try {
      await services.wants.update((d) {
        subscribed
            ? WantsRules.unsubscribe(d, name)
            : WantsRules.subscribe(d, name);
        return true;
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              subscribed
                  ? '已取消订阅 $name'
                  : '已订阅 $name：最近两个月和以后的新片，在 Windows 版点「检查新片」后会进想要清单',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('没能保存订阅：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WantsData?>(
    valueListenable: services.wants.data,
    builder: (context, d, _) {
      final subscribed = d?.sub(name) != null;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          subscribed
              ? FilledButton.tonalIcon(
                  icon: const Icon(Icons.notifications_active, size: 18),
                  label: const Text('已订阅'),
                  onPressed: () => _toggle(context, true),
                )
              : OutlinedButton.icon(
                  icon: const Icon(Icons.notifications_none, size: 18),
                  label: const Text('订阅新片'),
                  onPressed: () => _toggle(context, false),
                ),
          if (canCheckReleases)
            OutlinedButton.icon(
              icon: const Icon(Icons.travel_explore, size: 18),
              label: const Text('库外作品'),
              onPressed: () => showActorReleases(context, services, name),
            ),
        ],
      );
    },
  );
}
