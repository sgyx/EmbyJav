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
  });

  final EmbyClient client;
  final String itemId;
  final String title;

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
      await _session.open(item);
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

  String _format(Duration? d) {
    if (d == null) return '-';
    return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _session.ticket;
    final at = _session.lastReportedAt;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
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
