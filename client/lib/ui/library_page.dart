import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../session_store.dart';
import 'login_page.dart';
import 'player_page.dart';
import 'series_page.dart';

/// 技术验证用的片库页：选媒体库，按加入时间列出作品（单文件片和多段片）。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.store, required this.client});

  final SessionStore store;
  final EmbyClient client;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  List<EmbyItem> _views = [];
  EmbyItem? _view;
  List<EmbyItem> _works = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadViews();
  }

  Future<void> _loadViews() async {
    try {
      final views = (await widget.client.views())
          .where(
            (v) =>
                v.collectionType != 'boxsets' &&
                v.collectionType != 'playlists',
          )
          .toList();
      final saved = await widget.store.viewId();
      final view = views.firstWhere(
        (v) => v.id == saved,
        orElse: () =>
            views.firstWhere((v) => v.name == '视频', orElse: () => views.first),
      );
      setState(() {
        _views = views;
        _view = view;
      });
      await _loadWorks();
    } catch (e) {
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadWorks() async {
    setState(() => _loading = true);
    try {
      final works = await widget.client.latestWorks(_view!.id);
      setState(() {
        _works = works;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    await widget.client.logout();
    await widget.store.clear();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => LoginPage(store: widget.store)),
    );
  }

  void _open(EmbyItem work) {
    final page = work.isMultiPart
        ? SeriesPage(client: widget.client, series: work)
        : PlayerPage(
            client: widget.client,
            itemId: work.id,
            title: work.displayCode,
          );
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => page))
        .then((_) => _loadWorks());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('localemby 播放验证'),
        actions: [
          if (_views.isNotEmpty)
            DropdownButton<EmbyItem>(
              value: _view,
              underline: const SizedBox(),
              items: [
                for (final v in _views)
                  DropdownMenuItem(value: v, child: Text(v.name)),
              ],
              onChanged: (v) async {
                if (v == null) return;
                await widget.store.saveViewId(v.id);
                setState(() => _view = v);
                await _loadWorks();
              },
            ),
          IconButton(
            onPressed: _loadWorks,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            tooltip: '退出登录',
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!))
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                childAspectRatio: 0.55,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: _works.length,
              itemBuilder: (_, i) => _WorkCard(
                work: _works[i],
                imageUrl: widget.client.imageUrl(_works[i]),
                onTap: () => _open(_works[i]),
              ),
            ),
    );
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    required this.work,
    required this.imageUrl,
    required this.onTap,
  });

  final EmbyItem work;
  final String imageUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = work.runTimeTicks > 0
        ? work.positionTicks / work.runTimeTicks
        : 0.0;
    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black26),
                  ),
                ),
                if (work.isMultiPart)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Chip(
                      label: const Text('多段'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (progress > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(value: progress),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(work.displayCode, style: theme.textTheme.titleSmall),
          Text(
            work.actors.isEmpty
                ? (work.originalTitle ?? '')
                : work.actors.join('、'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
