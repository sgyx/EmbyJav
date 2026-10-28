import 'package:flutter/material.dart';

import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import 'app_shell.dart';
import 'player_page.dart';
import 'widgets.dart';

/// 作品详情：封面、资料、版本切换、播放、分段、同演员作品。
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

  Widget _playButtons() {
    final work = widget.work;
    if (_version.item.isMultiPart) {
      final target = _resumeSegment;
      if (target == null) {
        return const SizedBox(
          height: 40,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final resume = target.positionTicks > 0 && !target.played;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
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
          icon: const Icon(Icons.play_arrow),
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
    final theme = Theme.of(context);
    final s = widget.services;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget field(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 48, child: Text(k, style: muted)),
          Expanded(child: Text(v)),
        ],
      ),
    );
    final length = work.isMultiPart
        ? '${work.item.childCount ?? '-'} 段'
        : formatLength((_item ?? _version.item).runTime);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(work.code, style: theme.textTheme.headlineSmall),
        if (work.title != null) ...[
          const SizedBox(height: 4),
          SelectableText(work.title!, style: muted, maxLines: 3),
        ],
        const SizedBox(height: 12),
        if (work.cast.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in work.cast)
                Chip(
                  avatar: PersonAvatar(person: p, client: s.client, radius: 12),
                  label: Text(p.name),
                ),
            ],
          ),
        const SizedBox(height: 8),
        if (work.studios.isNotEmpty) field('厂牌', work.studios.join('、')),
        field('发行', formatDate(work.releaseDate)),
        field('时长', length),
        if (work.tags.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final t in work.tags.take(16))
                Chip(
                  label: Text(t),
                  visualDensity: VisualDensity.compact,
                  labelStyle: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ],
        if (work.versions.length > 1) ...[
          const SizedBox(height: 12),
          Text('版本', style: muted),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final v in work.versions)
                ChoiceChip(
                  label: Text(v.label),
                  selected: v == _version,
                  onSelected: (_) => _selectVersion(v),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (work.isVr)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'VR 片请在 Quest 上用 DeoVR 观看；这里也可以播放，但画面是左右两个平面',
              style: muted,
            ),
          ),
        if (_error != null)
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        _playButtons(),
      ],
    );
  }

  Widget _segmentList(BuildContext context) {
    final segs = _segments;
    if (segs == null || segs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Section(
      title: '分段',
      trailing: '${segs.length} 段',
      child: Column(
        children: [
          for (final s in segs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                s.played
                    ? Icons.check_circle
                    : (s.positionTicks > 0
                          ? Icons.play_circle
                          : Icons.circle_outlined),
                color: s.played
                    ? Colors.green
                    : (s.positionTicks > 0 ? theme.colorScheme.primary : null),
              ),
              title: Text(_segmentName(s)),
              subtitle: s.positionTicks > 0 && !s.played
                  ? LinearProgressIndicator(
                      value: s.runTimeTicks == 0
                          ? 0
                          : s.positionTicks / s.runTimeTicks,
                    )
                  : null,
              trailing: Text(
                s.played
                    ? '已看完 · ${formatDuration(s.runTime)}'
                    : s.positionTicks > 0
                    ? '${formatDuration(s.resumePosition)} / ${formatDuration(s.runTime)}'
                    : formatDuration(s.runTime),
              ),
              onTap: () => _play(s, '${widget.work.code} ${_segmentName(s)}'),
            ),
        ],
      ),
    );
  }

  List<Widget> _related(BuildContext context) {
    final s = widget.services;
    return [
      for (final actor in widget.work.actors.take(2))
        () {
          final others = s.repo
              .query(WorkQuery(actor: actor, sort: WorkSort.releaseDate))
              .where((w) => w.key != widget.work.key)
              .toList();
          if (others.isEmpty) return const SizedBox.shrink();
          return Section(
            title: '$actor 的其他作品',
            trailing: '共 ${others.length + 1} 部',
            child: CardRow(
              height: 250,
              itemWidth: 140,
              children: [
                for (final w in others.take(18))
                  PosterCard(
                    work: w,
                    client: s.client,
                    onTap: () => s.openWork(context, w),
                  ),
              ],
            ),
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final work = widget.work;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 1.5,
        child: NetImage(
          widget.services.client.backdropUrl(_version.item, maxWidth: 1200),
          decodeWidth: 1200,
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(work.code)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 115, child: cover),
                const SizedBox(width: 20),
                Expanded(flex: 100, child: _info(context)),
              ],
            )
          else ...[
            cover,
            const SizedBox(height: 12),
            _info(context),
          ],
          const SizedBox(height: 20),
          _segmentList(context),
          ..._related(context),
        ],
      ),
    );
  }
}
