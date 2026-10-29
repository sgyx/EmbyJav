import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../emby/image_cache.dart';

import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import '../platform.dart';
import '../player/vr_handoff.dart' show QuestPlayer;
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
    // 多段片把各段都交给播放页：播完一段接着播下一段，播放页里也能直接跳下一段
    final segs = _segments;
    final multi = segs != null && segs.length > 1 && segs.contains(item);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          client: widget.services.client,
          title: multi ? widget.work.code : title,
          parts: multi
              ? [for (final s in segs) PlayerPart(s.id, label: _segmentName(s))]
              : [PlayerPart(item.id)],
          index: multi ? segs.indexOf(item) : 0,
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

  /// VR 片：Quest 上交给 DeoVR（4XVR、Skybox 备选），不做续播；其他设备只能平面播放，不作为主要场景。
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
    Future<void> handOff(
      List<EmbyItem> segs, [
      QuestPlayer player = QuestPlayer.deoVr,
    ]) async {
      await handOffVr(
        context,
        services: widget.services,
        work: widget.work,
        version: _version,
        segments: segs,
        player: player,
      );
      _refresh();
    }

    final ready = segments != null && segments.isNotEmpty;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.view_in_ar, size: 20),
          label: const Text('在 DeoVR 播放'),
          onPressed: ready ? () => handOff(segments) : null,
        ),
        for (final p in [QuestPlayer.fourXvr, QuestPlayer.skybox])
          OutlinedButton(
            onPressed: ready ? () => handOff(segments, p) : null,
            child: Text('用 ${p.label}'),
          ),
        _vrPlayerButton(ready ? segments : null),
      ],
    );
  }

  /// Quest 上的普通片：除了在 App 里直接播（有续播和进度上报），也能交给 DeoVR / Skybox 当大屏幕看
  /// （用户 2026-10-29 定：只在 Quest 上出现；不标已看；多段片交给 DeoVR 时传整个片单）。
  Widget _withQuestPlayers(Widget direct) {
    if (!AppPlatform.isQuest) return direct;
    final multi = _version.item.isMultiPart;
    final segments = multi ? _segments : [_item ?? _version.item];
    final ready = segments != null && segments.isNotEmpty;
    Future<void> handOff([QuestPlayer player = QuestPlayer.deoVr]) async {
      await handOffVr(
        context,
        services: widget.services,
        work: widget.work,
        version: _version,
        // Skybox、4XVR 一次只能放一段：多段片给它续播目标那段
        segments: player != QuestPlayer.deoVr && multi
            ? [_resumeSegment!]
            : segments!,
        player: player,
      );
      _refresh();
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        direct,
        OutlinedButton.icon(
          icon: const Icon(Icons.view_in_ar, size: 18),
          label: const Text('在 DeoVR 播放'),
          onPressed: ready ? () => handOff() : null,
        ),
        for (final p in [QuestPlayer.fourXvr, QuestPlayer.skybox])
          OutlinedButton(
            onPressed: ready ? () => handOff(p) : null,
            child: Text('用 ${p.label}'),
          ),
        _vrPlayerButton(ready ? segments : null),
      ],
    );
  }

  /// 自己做的试验播放器（quest_player/，2026-10-29 用来和 4XVR、DeoVR 对比）：
  /// 交全部分段，从续播位置接着播；它自己把进度报回 Emby，所以 VR 片也有续播了。
  Widget _vrPlayerButton(List<EmbyItem>? segments) {
    Future<void> play(List<EmbyItem> segs) async {
      final target = segs.length > 1
          ? (_resumeSegment ?? segs.first)
          : segs.first;
      final inProgress = target.positionTicks > 0 && !target.played;
      await handOffVr(
        context,
        services: widget.services,
        work: widget.work,
        version: _version,
        segments: segs,
        player: QuestPlayer.embyJavVr,
        startIndex: segs.indexOf(target).clamp(0, segs.length - 1),
        start: inProgress ? target.resumePosition : Duration.zero,
      );
      _refresh();
    }

    return OutlinedButton.icon(
      icon: const Icon(Icons.science_outlined, size: 18),
      label: Text(QuestPlayer.embyJavVr.label),
      onPressed: segments == null ? null : () => play(segments),
    );
  }

  Widget _playButtons() {
    final work = widget.work;
    if (work.isVr) return _vrPlayButtons();
    return _withQuestPlayers(_directPlayButtons());
  }

  Widget _directPlayButtons() {
    final work = widget.work;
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

  Widget _info(BuildContext context, {required bool wide}) {
    final work = widget.work;
    final t = AppTokens.of(context);
    final s = widget.services;
    final length = work.isMultiPart
        ? '${work.item.childCount ?? '-'} 段'
        : formatLength((_item ?? _version.item).runTime);
    final tags = s.repo.tagsOf(work);
    final eyebrow = [
      if (work.studios.isNotEmpty) work.studios.first,
      if (work.year != null) '${work.year}',
      if (work.isVr) 'VR',
    ].join('  ·  ');
    // 主次按钮放大一号：详情页的播放是整个 App 最重要的一个动作
    final theme = Theme.of(context);
    const big = WidgetStatePropertyAll(Size(0, 46));
    const bigPad = WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 22));
    final buttons = Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: theme.filledButtonTheme.style?.copyWith(
            minimumSize: big,
            padding: bigPad,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: theme.outlinedButtonTheme.style?.copyWith(
            minimumSize: big,
            padding: bigPad,
            backgroundColor: WidgetStatePropertyAll(t.panel),
          ),
        ),
      ),
      child: _playButtons(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow.isNotEmpty) ...[
          Text(
            eyebrow.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: eyebrowStyle(t),
          ),
          const SizedBox(height: 8),
        ],
        // 番号是这一页的「片名」：大号粗体、字距收紧，杂志封面的刊名那样
        SelectableText(
          work.code,
          maxLines: 1,
          style: TextStyle(
            fontSize: wide ? 46 : 36,
            fontWeight: FontWeight.w800,
            letterSpacing: wide ? -1.4 : -1,
            height: 1.05,
            color: t.ink,
          ),
        ),
        if (work.title != null) ...[
          const SizedBox(height: 10),
          // 不设 maxLines：SelectableText 会按最大行数预留高度，短标题下面空一大块
          SelectableText(
            work.title!,
            style: TextStyle(fontSize: 14.5, height: 1.6, color: t.ink2),
          ),
        ],
        const SizedBox(height: 20),
        _FactStrip(
          facts: [
            if (work.studios.isNotEmpty)
              _Fact(
                '厂牌',
                work.studios.first,
                onTap: () => s.openStudio(context, work.studios.first),
              ),
            for (final series in s.repo.seriesOf(work).take(1))
              _Fact(
                '系列',
                series.name,
                onTap: () => s.openGroup(context, series, kind: '系列'),
              ),
            _Fact('发行', formatDate(work.releaseDate)),
            _Fact('时长', length),
          ],
        ),
        const SizedBox(height: 24),
        if (work.isVr)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: t.accentSoft,
              borderRadius: BorderRadius.circular(AppTokens.radiusControl),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.view_in_ar_rounded, size: 16, color: t.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppPlatform.isQuest
                        ? '投影 ${projectionOf(work).label}。DeoVR 不记播放位置，每次从头播；'
                              '点播放即在 Emby 里记为看过。DeoVR 已经开着时会被重新打开。'
                        : 'VR 片请在 Quest 上用 DeoVR 观看；在这里播放只能看到左右两个平面画面。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: t.ink2,
                    ),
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
              style: TextStyle(fontSize: 12.5, color: theme.colorScheme.error),
            ),
          ),
        buttons,
        if (work.cast.isNotEmpty) ...[
          const SizedBox(height: 28),
          const _Label('演员'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
          const SizedBox(height: 24),
          const _Label('版本'),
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
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 24),
          const _Label('标签'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final tag in tags.take(16)) _Tag(tag)],
          ),
        ],
      ],
    );
  }

  Widget _segmentList(BuildContext context) {
    final segs = _segments;
    if (segs == null || segs.isEmpty) return const SizedBox.shrink();
    final t = AppTokens.of(context);
    // 一行只有序号、名字和时长，拉满 1280 宽时中间空得发虚；标题和列表一起限宽，右侧的段数才对得齐
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 892),
      child: Section(
        title: '分段',
        trailing: '${segs.length} 段',
        // 一块抬起的表面，行与行之间细线分隔；行首是大号序号（01、02），比图标更像目录
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
            border: Border.all(color: t.lineSoft, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, s) in segs.indexed) ...[
                if (i > 0)
                  Container(
                    height: 0.8,
                    margin: const EdgeInsets.only(left: 64),
                    color: t.lineSoft,
                  ),
                _segmentRow(context, s, i),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _segmentRow(BuildContext context, EmbyItem s, int i) {
    final t = AppTokens.of(context);
    final inProgress = s.positionTicks > 0 && !s.played;
    final number = (s.indexNumber ?? i + 1).toString().padLeft(2, '0');
    return HoverSurface(
      radius: 0,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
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
          SizedBox(
            width: 34,
            child: Text(
              number,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: inProgress ? t.accent : (s.played ? t.muted : t.ink),
                fontFeatures: tabular,
              ),
            ),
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
                    fontWeight: FontWeight.w600,
                    color: s.played ? t.muted : t.ink,
                  ),
                ),
                if (inProgress) ...[
                  const SizedBox(height: 7),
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
          const SizedBox(width: 10),
          Icon(
            s.played ? Icons.check_rounded : Icons.play_arrow_rounded,
            size: 18,
            color: inProgress ? t.accent : t.muted,
          ),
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
    final size = MediaQuery.sizeOf(context);
    // 详情页盖住侧栏、占满窗口，所以按窗口宽度判断；800 宽的 Mac 默认窗口也用左右排
    final wide = size.width >= 760;
    final backdrop = widget.services.client.backdropUrl(
      _version.item,
      maxWidth: 1200,
    );
    final cover = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating - 4),
        boxShadow: [
          BoxShadow(
            color: t.shadow,
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating - 4),
        border: Border.all(color: t.line, width: 0.8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating - 4),
        child: AspectRatio(
          aspectRatio: 1.5,
          child: NetImage(backdrop, decodeWidth: 1200),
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
                const SizedBox(width: 40),
                Expanded(flex: 100, child: _info(context, wide: true)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cover,
                const SizedBox(height: 24),
                _info(context, wide: false),
              ],
            ),
    );

    return Scaffold(
      body: Stack(
        children: [
          // 氛围光：同一张封面铺满页面顶部，往下渐隐进底色；固定不动，内容从它上面滚过
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: wide ? 620 : 520,
            child: _Ambient(url: backdrop),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SubpageBar(),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(pad - 6, 18, pad - 6, 40),
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1280),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              header,
                              const SizedBox(height: 44),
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
        ],
      ),
    );
  }
}

/// 详情页顶部的氛围光：把封面按 40px 宽解码再拉大，本身就是一片柔和的色块，
/// 不用实时模糊（BackdropFilter / ImageFiltered 在 Quest 的高分辨率下每帧都贵）。
/// 磁盘上和大封面共用同一张图，只是解码得极小。
class _Ambient extends StatelessWidget {
  const _Ambient({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // ClipRect：模糊会往外渗，不裁的话氛围光底边外面多出一道淡淡的边
    return IgnorePointer(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: dark ? 0.5 : 0.38,
              child: ImageFiltered(
                // 小图拉大后还有块状边缘，再轻轻模糊一下；半径小、只作用在这一块上，开销可以忽略
                imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Image(
                  image: ResizeImage(EmbyImageProvider.of(url), width: 40),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.35, 1],
                  colors: [
                    t.ground.withValues(alpha: 0.35),
                    t.ground.withValues(alpha: 0.55),
                    t.ground,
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

/// 一排事实：上面是淡色小标签，下面是值（杂志版权页那样），之间只留空。
/// 不画竖线分隔：窄窗口里会换行，换到第二行开头的那条竖线很难看。
class _FactStrip extends StatelessWidget {
  const _FactStrip({required this.facts});

  final List<_Fact> facts;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 32, runSpacing: 14, children: facts);
}

class _Fact extends StatefulWidget {
  const _Fact(this.k, this.v, {this.onTap});

  final String k;
  final String v;
  final VoidCallback? onTap;

  @override
  State<_Fact> createState() => _FactState();
}

class _FactState extends State<_Fact> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.k,
          style: TextStyle(
            fontSize: 11,
            color: t.muted,
            letterSpacing: 1,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.v,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _hover ? t.accent : t.ink,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              if (widget.onTap != null) ...[
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: _hover ? t.accent : t.muted,
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (widget.onTap == null) return body;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(onTap: widget.onTap, child: body),
    );
  }
}

/// 资料区的小节名：淡色、拉开字距。
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w600,
        color: AppTokens.of(context).muted,
      ),
    ),
  );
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
      height: 40,
      padding: const EdgeInsets.only(left: 4, right: 14),
      decoration: BoxDecoration(
        color: t.panel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.line, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PersonAvatar(person: person, client: services.client, radius: 16),
          const SizedBox(width: 9),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: t.ink,
              ),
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

/// 标签：只展示，细线描边的小胶囊、前面一个淡色 #，避免看起来像能点的筛选。
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.lineSoft),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '# ',
              style: TextStyle(color: t.muted),
            ),
            TextSpan(text: text),
          ],
        ),
        style: TextStyle(fontSize: 12, color: t.ink2),
      ),
    );
  }
}
