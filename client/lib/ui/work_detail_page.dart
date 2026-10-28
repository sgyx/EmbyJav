import 'package:flutter/material.dart';

import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import '../platform.dart';
import 'app_shell.dart';
import 'player_page.dart';
import 'theme.dart';
import 'vr_actions.dart';
import 'widgets.dart';

/// 作品详情：封面、资料、版本切换、播放、分段、同演员作品。
/// 宽屏左封面右资料，窄屏上下排；资料区不套卡片框，用字号和留白分层。
class WorkDetailPage extends StatefulWidget {
  const WorkDetailPage({super.key, required this.services, required this.work});

  final AppServices services;
  final Work work;

  @override
  State<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends State<WorkDetailPage> {
  late WorkVersion _version = widget.work.primary;

  /// 当前版本的最新状态（播放回来后刷新，用于续播位置）。
  EmbyItem? _item;
  List<EmbyItem>? _segments;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
    // 「同系列作品」要等后台把合集读完
    final repo = widget.services.repo;
    if (!repo.seriesLoaded) {
      repo.loadSeries().then((_) {
        if (mounted) setState(() {});
      }, onError: (_) {});
    }
  }

  Future<void> _refresh() async {
    final client = widget.services.client;
    final id = _version.item.id;
    try {
      if (_version.item.isMultiPart) {
        final segments = await client.segments(id);
        if (mounted && id == _version.item.id) {
          setState(() => _segments = segments);
        }
      } else {
        final item = await client.item(id);
        if (mounted && id == _version.item.id) setState(() => _item = item);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _selectVersion(WorkVersion v) {
    setState(() {
      _version = v;
      _item = null;
      _segments = null;
      _error = null;
    });
    _refresh();
  }

  Future<void> _play(
    EmbyItem item,
    String title, {
    bool fromStart = false,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          client: widget.services.client,
          itemId: item.id,
          title: title,
          fromStart: fromStart,
        ),
      ),
    );
    _refresh();
  }

  /// 多段片：续播目标是看到一半的那段，否则是第一段没看的，都看完了就是第一段。
  EmbyItem? get _resumeSegment {
    final segs = _segments;
    if (segs == null || segs.isEmpty) return null;
    return segs.where((s) => s.positionTicks > 0 && !s.played).firstOrNull ??
        segs.where((s) => !s.played).firstOrNull ??
        segs.first;
  }

  String _segmentName(EmbyItem s) =>
      '第 ${s.indexNumber ?? (_segments!.indexOf(s) + 1)} 段';

  /// VR 片：Quest 上交给 DeoVR（Skybox 备选），不做续播；其他设备只能平面播放，不作为主要场景。
  Widget _vrPlayButtons() {
    final multi = _version.item.isMultiPart;
    final segments = multi ? _segments : [_item ?? _version.item];
    if (!AppPlatform.isQuest) {
      return OutlinedButton.icon(
        icon: const Icon(Icons.play_arrow_rounded, size: 20),
        label: const Text('在本机播放（平面）'),
        onPressed: segments == null || segments.isEmpty
            ? null
            : () => _play(
                segments.first,
                multi
                    ? '${widget.work.code} ${_segmentName(segments.first)}'
                    : widget.work.code,
                fromStart: true,
              ),
      );
    }
    Future<void> handOff(List<EmbyItem> segs, {bool skybox = false}) async {
      await handOffVr(
        context,
        services: widget.services,
        work: widget.work,
        version: _version,
        segments: segs,
        skybox: skybox,
      );
      _refresh();
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.view_in_ar, size: 20),
          label: const Text('在 DeoVR 播放'),
          onPressed: segments == null || segments.isEmpty
              ? null
              : () => handOff(segments),
        ),
        OutlinedButton(
          onPressed: segments == null || segments.isEmpty
              ? null
              : () => handOff(segments, skybox: true),
          child: const Text('用 Skybox'),
        ),
      ],
    );
  }

  Widget _playButtons() {
    final work = widget.work;
    if (work.isVr) return _vrPlayButtons();
    if (_version.item.isMultiPart) {
      final target = _resumeSegment;
      if (target == null) {
        return const SizedBox(
          height: AppTokens.controlHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      }
      final resume = target.positionTicks > 0 && !target.played;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: Text(
              resume
                  ? '继续${_segmentName(target)} ${formatDuration(target.resumePosition)}'
                  : '播放${_segmentName(target)}',
            ),
            onPressed: () =>
                _play(target, '${work.code} ${_segmentName(target)}'),
          ),
          OutlinedButton(
            onPressed: () => _play(
              _segments!.first,
              '${work.code} ${_segmentName(_segments!.first)}',
              fromStart: true,
            ),
            child: const Text('从头播放'),
          ),
        ],
      );
    }
    final item = _item ?? _version.item;
    final resume = item.positionTicks > 0 && !item.played;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.play_arrow_rounded, size: 20),
          label: Text(
            resume ? '继续播放 ${formatDuration(item.resumePosition)}' : '播放',
          ),
          onPressed: () => _play(item, work.code),
        ),
        if (resume)
          OutlinedButton(
            onPressed: () => _play(item, work.code, fromStart: true),
            child: const Text('从头播放'),
          ),
      ],
    );
  }

  Widget _info(BuildContext context) {
    final work = widget.work;
    final t = AppTokens.of(context);
    final s = widget.services;
    final length = work.isMultiPart
        ? '${work.item.childCount ?? '-'} 段'
        : formatLength((_item ?? _version.item).runTime);
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: t.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          work.code,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (work.title != null) ...[
          const SizedBox(height: 6),
          SelectableText(
            work.title!,
            maxLines: 3,
            style: TextStyle(fontSize: 14, height: 1.5, color: t.ink2),
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 20,
          runSpacing: 6,
          children: [
            if (work.studios.isNotEmpty)
              _Meta(
                '厂牌',
                work.studios.first,
                onTap: () => s.openStudio(context, work.studios.first),
              ),
            for (final series in s.repo.seriesOf(work).take(1))
              _Meta(
                '系列',
                series.name,
                onTap: () => s.openGroup(context, series, kind: '系列'),
              ),
            _Meta('发行', formatDate(work.releaseDate)),
            _Meta('时长', length),
          ],
        ),
        if (work.cast.isNotEmpty) ...[
          const SizedBox(height: 18),
          label('演员'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in work.cast)
                _CastChip(
                  person: p,
                  services: s,
                  onTap: () => s.openActor(context, p.name),
                ),
            ],
          ),
        ],
        if (work.versions.length > 1) ...[
          const SizedBox(height: 18),
          label('版本'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in work.versions)
                Pill(
                  label: v.label,
                  selected: v == _version,
                  onTap: () => _selectVersion(v),
                ),
            ],
          ),
        ],
        const SizedBox(height: 22),
        if (work.isVr)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
              border: Border.all(color: t.lineSoft),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.view_in_ar_outlined, size: 16, color: t.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppPlatform.isQuest
                        ? '投影 ${projectionOf(work).label}。DeoVR 不记播放位置，每次从头播；'
                              '点播放即在 Emby 里记为看过。DeoVR 已经开着时会被重新打开。'
                        : 'VR 片请在 Quest 上用 DeoVR 观看；在这里播放只能看到左右两个平面画面。',
                    style: TextStyle(fontSize: 12.5, color: t.ink2),
                  ),
                ),
              ],
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        _playButtons(),
        if (s.repo.tagsOf(work).isNotEmpty) ...[
          const SizedBox(height: 22),
          label('标签'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in s.repo.tagsOf(work).take(16)) _Tag(tag),
            ],
          ),
        ],
      ],
    );
  }

  Widget _segmentList(BuildContext context) {
    final segs = _segments;
    if (segs == null || segs.isEmpty) return const SizedBox.shrink();
    final t = AppTokens.of(context);
    return Section(
      title: '分段',
      trailing: '${segs.length} 段',
      child: Column(
        children: [
          for (final s in segs)
            () {
              final inProgress = s.positionTicks > 0 && !s.played;
              return HoverSurface(
                radius: AppTokens.radiusSurface,
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 10,
                ),
                // Quest 上的 VR 片：点哪段就让 DeoVR 只播哪段
                onTap: widget.work.isVr && AppPlatform.isQuest
                    ? () => handOffVr(
                        context,
                        services: widget.services,
                        work: widget.work,
                        version: _version,
                        segments: [s],
                      ).then((_) => _refresh())
                    : () => _play(s, '${widget.work.code} ${_segmentName(s)}'),
                child: Row(
                  children: [
                    Icon(
                      s.played
                          ? Icons.check_circle
                          : (inProgress
                                ? Icons.play_circle_fill
                                : Icons.play_circle_outline),
                      size: 20,
                      color: s.played
                          ? t.muted
                          : (inProgress ? t.accent : t.ink2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _segmentName(s),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: s.played ? t.muted : t.ink,
                            ),
                          ),
                          if (inProgress) ...[
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: s.runTimeTicks == 0
                                    ? 0
                                    : s.positionTicks / s.runTimeTicks,
                                minHeight: 3,
                                backgroundColor: t.sunk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      s.played
                          ? '已看完 · ${formatDuration(s.runTime)}'
                          : inProgress
                          ? '${formatDuration(s.resumePosition)} / ${formatDuration(s.runTime)}'
                          : formatDuration(s.runTime),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: t.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }

  List<Widget> _related(BuildContext context) {
    final s = widget.services;
    Widget row(String title, List<Work> works, int total) => Section(
      title: title,
      trailing: '共 $total 部',
      child: CardRow(
        height: 296,
        itemWidth: 160,
        children: [
          for (final w in works.take(18))
            PosterCard(
              work: w,
              client: s.client,
              onTap: () => s.openWork(context, w),
            ),
        ],
      ),
    );
    return [
      for (final series in s.repo.seriesOf(widget.work).take(1))
        () {
          final others = series.works
              .where((w) => w.key != widget.work.key)
              .toList();
          if (others.isEmpty) return const SizedBox.shrink();
          return row('同系列：${series.name}', others, series.works.length);
        }(),
      for (final actor in widget.work.actors.take(2))
        () {
          final others = s.repo
              .query(WorkQuery(actor: actor, sort: WorkSort.releaseDate))
              .where((w) => w.key != widget.work.key)
              .toList();
          if (others.isEmpty) return const SizedBox.shrink();
          return row('$actor 的其他作品', others, others.length + 1);
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    // 详情页盖住侧栏、占满窗口，所以按窗口宽度判断；800 宽的 Mac 默认窗口也用左右排
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final cover = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
        border: Border.all(color: t.lineSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: 1.5,
        child: NetImage(
          widget.services.client.backdropUrl(_version.item, maxWidth: 1200),
          decodeWidth: 1200,
        ),
      ),
    );
    // 封面和资料不在悬停外圈里，补上卡片那 6px，左边缘和分段、卡片对齐
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 115, child: cover),
                const SizedBox(width: 28),
                Expanded(flex: 100, child: _info(context)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cover, const SizedBox(height: 18), _info(context)],
            ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SubpageBar(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(pad - 6, 16, pad - 6, 32),
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          header,
                          const SizedBox(height: 32),
                          _segmentList(context),
                          ..._related(context),
                        ],
                      ),
                    ),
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

/// 「厂牌 S1」这样的一对：键用淡色，值用正文色。能点的值悬停时加下划线。
class _Meta extends StatefulWidget {
  const _Meta(this.k, this.v, {this.onTap});

  final String k;
  final String v;
  final VoidCallback? onTap;

  @override
  State<_Meta> createState() => _MetaState();
}

class _MetaState extends State<_Meta> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final text = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${widget.k}  ',
            style: TextStyle(color: t.muted),
          ),
          TextSpan(
            text: widget.v,
            style: TextStyle(
              color: t.ink,
              decoration: _hover ? TextDecoration.underline : null,
              decorationColor: t.ink2,
            ),
          ),
        ],
      ),
      style: const TextStyle(fontSize: 13, fontFeatures: tabular),
    );
    if (widget.onTap == null) return text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(onTap: widget.onTap, child: text),
    );
  }
}

/// 演员胶囊：头像 + 名字，点了进演员页。
class _CastChip extends StatelessWidget {
  const _CastChip({
    required this.person,
    required this.services,
    required this.onTap,
  });

  final EmbyPerson person;
  final AppServices services;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final chip = Container(
      height: 34,
      padding: const EdgeInsets.only(left: 3, right: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PersonAvatar(person: person, client: services.client, radius: 13),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: t.ink),
            ),
          ),
        ],
      ),
    );
    return HoverSurface(
      onTap: onTap,
      radius: 999,
      padding: EdgeInsets.zero,
      child: chip,
    );
  }
}

/// 标签：只展示，比筛选胶囊小一号、没有边框，避免看起来能点。
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: t.sunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: t.ink2)),
    );
  }
}
