import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import '../session_store.dart';
import 'home_page.dart';
import 'library_browser_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'widgets.dart';
import 'work_detail_page.dart';

/// 各页面共用的东西：Emby 连接、片库、本地设置。
class AppServices {
  AppServices({required this.client, required this.store, required this.repo});

  final EmbyClient client;
  final SessionStore store;
  final LibraryRepository repo;

  Future<void> openWork(BuildContext context, Work work) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WorkDetailPage(services: this, work: work),
        ),
      );

  Future<void> openSearch(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => SearchPage(services: this)));
}

/// 登录后的主框架：先选媒体库、读完片库，再显示导航。
/// 宽屏（Mac、Windows、平板横屏）用左侧导航栏，窄屏（手机）用底部标签。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.client, required this.store});

  final EmbyClient client;
  final SessionStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

enum _Dest {
  home('首页', Icons.home_outlined, Icons.home),
  library('片库', Icons.grid_view_outlined, Icons.grid_view),
  actors('演员', Icons.person_outline, Icons.person),
  studios('厂牌', Icons.business_outlined, Icons.business),
  series('系列', Icons.collections_bookmark_outlined, Icons.collections_bookmark),
  vr('VR', Icons.view_in_ar_outlined, Icons.view_in_ar),
  wants('想要', Icons.favorite_border, Icons.favorite),
  settings('设置', Icons.settings_outlined, Icons.settings);

  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 手机底部只放 4 个，厂牌、系列、VR 从片库筛选进入，设置在首页右上角。
const _mobileDests = [_Dest.home, _Dest.library, _Dest.actors, _Dest.wants];

class _AppShellState extends State<AppShell> {
  AppServices? _services;
  String? _error;
  String _step = '读取媒体库';
  _Dest _dest = _Dest.home;
  int _homeVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _step = '读取媒体库';
    });
    try {
      final views = (await widget.client.views())
          .where(
            (v) =>
                v.collectionType != 'boxsets' &&
                v.collectionType != 'playlists',
          )
          .toList();
      if (views.isEmpty) throw StateError('Emby 里没有媒体库');
      final saved = await widget.store.viewId();
      final EmbyItem view = views.firstWhere(
        (v) => v.id == saved,
        orElse: () =>
            views.firstWhere((v) => v.name == '视频', orElse: () => views.first),
      );
      setState(() => _step = '读取「${view.name}」的作品');
      final repo = LibraryRepository(widget.client, view.id);
      await repo.load();
      setState(
        () => _services = AppServices(
          client: widget.client,
          store: widget.store,
          repo: repo,
        ),
      );
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<void> _reload() async {
    await _services?.repo.load();
    setState(() => _homeVersion++);
  }

  Widget _page(AppServices s) => switch (_dest) {
    _Dest.home => HomePage(
      key: ValueKey(_homeVersion),
      services: s,
      onShowAll: (q) => setState(() {
        _dest = q.flags.contains(WorkFlag.vr) ? _Dest.vr : _Dest.library;
      }),
      onSettings: () => setState(() => _dest = _Dest.settings),
    ),
    _Dest.library => LibraryBrowserPage(
      key: const ValueKey('library'),
      services: s,
      title: '片库',
    ),
    _Dest.vr => LibraryBrowserPage(
      key: const ValueKey('vr'),
      services: s,
      title: 'VR',
      fixed: const {WorkFlag.vr},
    ),
    _Dest.settings => SettingsPage(services: s, onReload: _reload),
    _Dest.actors ||
    _Dest.studios ||
    _Dest.series => _ComingSoon(_dest.label, 'P3-2'),
    _Dest.wants => const _ComingSoon('想要', 'P5'),
  };

  @override
  Widget build(BuildContext context) {
    final s = _services;
    if (s == null) {
      return Scaffold(
        body: Center(
          child: _error != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('重试')),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(_step),
                  ],
                ),
        ),
      );
    }

    final wide = MediaQuery.sizeOf(context).width >= navBreakpoint;
    if (wide) {
      final dests = _Dest.values;
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: MediaQuery.sizeOf(context).width >= 1100,
              selectedIndex: dests.indexOf(_dest),
              onDestinationSelected: (i) => setState(() => _dest = dests[i]),
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: '搜索番号、演员、标题',
                  onPressed: () => s.openSearch(context),
                ),
              ),
              destinations: [
                for (final d in dests)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _page(s)),
          ],
        ),
      );
    }

    final index = _mobileDests.indexOf(_dest);
    return Scaffold(
      body: _page(s),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index < 0 ? 0 : index,
        onDestinationSelected: (i) => setState(() => _dest = _mobileDests[i]),
        destinations: [
          for (final d in _mobileDests)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selectedIcon),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

class _ComingSoon extends StatelessWidget {
  const _ComingSoon(this.title, this.phase);

  final String title;
  final String phase;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(child: Text('「$title」在 $phase 阶段实现')),
    );
  }
}
