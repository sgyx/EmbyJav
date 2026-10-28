import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../emby/emby_client.dart';
import '../player/playback_session.dart';

/// 播放页：media_kit 自带的桌面/移动控件，底部显示进度上报状态，便于验证。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.client,
    required this.itemId,
    required this.title,
    this.fromStart = false,
  });

  final EmbyClient client;
  final String itemId;
  final String title;

  /// 从头播放，忽略 Emby 记录的续播位置。
  final bool fromStart;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlaybackSession _session = PlaybackSession(widget.client)
    ..onReport = _refresh;
  String? _error;
  bool _ready = false;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final item = await widget.client.item(widget.itemId);
      await _session.open(item, fromStart: widget.fromStart);
      setState(() => _ready = true);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  /// 字幕菜单：外挂字幕（来自 Emby）、内嵌轨道（来自视频文件）、关闭。
  Widget _subtitleMenu() {
    return PopupMenuButton<void Function()>(
      icon: const Icon(Icons.subtitles_outlined),
      tooltip: '字幕',
      onSelected: (action) => action(),
      itemBuilder: (_) {
        final externals = _session.ticket?.externalSubtitles ?? const [];
        final embedded = _session.embeddedSubtitles;
        final current = _session.player.state.track.subtitle;
        PopupMenuItem<void Function()> item(
          String label,
          bool selected,
          void Function() action,
        ) => PopupMenuItem(
          value: action,
          child: Row(
            children: [
              Icon(selected ? Icons.check : null, size: 18),
              const SizedBox(width: 8),
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
            ],
          ),
        );
        return [
          item(
            '关闭字幕',
            _session.activeExternal == null && current.id == 'no',
            _session.disableSubtitles,
          ),
          if (externals.isNotEmpty) const PopupMenuDivider(),
          for (final s in externals)
            item(
              '外挂：${s.label}',
              _session.activeExternal?.index == s.index,
              () => _session.selectExternal(s),
            ),
          if (embedded.isNotEmpty) const PopupMenuDivider(),
          for (final t in embedded)
            item(
              '内嵌：${t.title ?? t.language ?? '轨道 ${t.id}'}',
              _session.activeExternal == null && current.id == t.id,
              () => _session.selectEmbedded(t),
            ),
          if (externals.isEmpty && embedded.isEmpty)
            const PopupMenuItem(enabled: false, child: Text('这部片没有字幕轨道')),
        ];
      },
    );
  }

  String _format(Duration? d) {
    if (d == null) return '-';
    return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _session.ticket;
    final at = _session.lastReportedAt;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [if (_ready) _subtitleMenu()],
      ),
      body: Column(
        children: [
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!))
                : !_ready
                ? const Center(child: CircularProgressIndicator())
                : Video(controller: _session.controller),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Colors.black54,
            child: Text(
              [
                if (ticket != null)
                  '直传 ${ticket.container.toUpperCase()} · ${(ticket.size / 1024 / 1024 / 1024).toStringAsFixed(2)} GB',
                '最近上报 ${_format(_session.lastReported)}'
                    '${at == null ? '' : '（${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}:${at.second.toString().padLeft(2, '0')}）'}',
                if (_ready) '字幕 ${_session.currentSubtitleLabel}',
                if (_session.lastError != null) _session.lastError!,
              ].join('    '),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
