import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import 'player_page.dart';

/// 多段片：剧集当作一部作品，分集当作片段。
class SeriesPage extends StatefulWidget {
  const SeriesPage({super.key, required this.client, required this.series});

  final EmbyClient client;
  final EmbyItem series;

  @override
  State<SeriesPage> createState() => _SeriesPageState();
}

class _SeriesPageState extends State<SeriesPage> {
  List<EmbyItem>? _segments;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final segments = await widget.client.segments(widget.series.id);
      setState(() => _segments = segments);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  String _format(Duration d) =>
      '${d.inHours > 0 ? '${d.inHours}:' : ''}${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    return Scaffold(
      appBar: AppBar(title: Text(series.displayCode)),
      body: _error != null
          ? Center(child: Text(_error!))
          : _segments == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (series.originalTitle != null) Text(series.originalTitle!),
                if (series.actors.isNotEmpty)
                  Text('演员：${series.actors.join('、')}'),
                const SizedBox(height: 12),
                for (final (i, s) in _segments!.indexed)
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline),
                    title: Text('第 ${s.indexNumber ?? i + 1} 段'),
                    subtitle: Text(
                      s.played
                          ? '已看完'
                          : s.positionTicks > 0
                          ? '看到 ${_format(s.resumePosition)} / ${_format(s.runTime)}'
                          : _format(s.runTime),
                    ),
                    onTap: () => Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (_) => PlayerPage(
                              client: widget.client,
                              itemId: s.id,
                              title:
                                  '${series.displayCode} 第 ${s.indexNumber ?? i + 1} 段',
                            ),
                          ),
                        )
                        .then((_) => _load()),
                  ),
              ],
            ),
    );
  }
}
