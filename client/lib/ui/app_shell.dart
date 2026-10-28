import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/wants.dart';
import '../library/work.dart';
import '../platform.dart';
import '../session_store.dart';
import 'actors_page.dart';
import 'import_link.dart';
import 'group_list_page.dart';
import 'exit_guard.dart';
import 'home_page.dart';
import 'import_page.dart';
import 'library_browser_page.dart';
import 'login_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'vr_page.dart';
import 'wants_actions.dart';
import 'wants_page.dart';
import 'side_nav.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work_collection_page.dart';
import 'work_detail_page.dart';

/// 各页面共用的东西：Emby 连接、片库、本地设置。
class AppServices {
  AppServices({required this.client, required this.store, required this.repo})
    : imports = ImportLink(store),
      wants = WantsStore(client);

  final EmbyClient client;
  final SessionStore store;
  final LibraryRepository repo;

  /// 导入工具（只在 Windows 上有）。
  final ImportLink imports;

  /// 想要清单和订阅（存在 Emby 里，各设备共用）。
  final WantsStore wants;

  Future<void> openWork(BuildContext context, Work work) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WorkDetailPage(services: this, work: work),
        ),
      );

  Future<void> openSearch(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => SearchPage(services: this)));

  Future<void> openActor(BuildContext context, String name) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => actorPage(this, name)));

  Future<void> openGroup(
    BuildContext context,
    WorkGroup group, {
    required String kind,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => WorkCollectionPage(
        services: this,
        title: group.name,
        subtitle: '$kind · ${group.works.length} 部',
        works: group.works,
      ),
    ),
  );

  Future<void> openStudio(BuildContext context, String name) {
    final group = repo.studioGroups().where((g) => g.name == name).firstOrNull;
    if (group == null) return Future.value();
    return openGroup(context, group, kind: '厂牌');
  }

  Widget studiosPage() => GroupListPage(
    key: const ValueKey('studios'),
    services: this,
    title: '厂牌',
    load: () async => repo.studioGroups(),
    onOpen: (context, g) => openGroup(context, g, kind: '厂牌'),
  );

  Widget seriesPage() => GroupListPage(
    key: const ValueKey('series'),
    services: this,
    title: '系列',
    loadingText: '正在读取 Emby 合集',
    load: () async {
      await repo.loadSeries();
      return repo.series;
    },
    onOpen: (context, g) => openGroup(context, g, kind: '系列'),
  );

  Future<void> openStudiosPage(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => studiosPage()));

  Future<void> openSeriesPage(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => seriesPage()));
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
  home('首页', Icons.home_outlined, Icons.home_rounded),
  library('片库', Icons.grid_view_outlined, Icons.grid_view_rounded),
  actors('演员', Icons.person_outline_rounded, Icons.person_rounded),
  studios('厂牌', Icons.domain_outlined, Icons.domain_rounded),
  series('系列', Icons.layers_outlined, Icons.layers_rounded),
  vr('VR', Icons.view_in_ar_outlined, Icons.view_in_ar_rounded),
  wants('想要', Icons.favorite_border_rounded, Icons.favorite_rounded),
  imports('导入', Icons.move_to_inbox_outlined, Icons.move_to_inbox_rounded),
  settings('设置', Icons.settings_outlined, Icons.settings_rounded);

  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 手机底部只放 4 个，厂牌、系列、VR 从片库页标题右侧进入，设置在首页右上角。
const _mobileDests = [_Dest.home, _Dest.library, _Dest.actors, _Dest.wants];

class _AppShellState extends State<AppShell> {
  AppServices? _services;
  String? _error;
  String _step = '读取媒体库';

  /// Quest 上默认进 VR 专区（P3 设计：VR 只在 Quest 上看）。
  _Dest _dest = AppPlatform.isQuest ? _Dest.vr : _Dest.home;

  /// 侧栏展开状态；null 表示还没手动切换过，按窗口宽度决定。
  bool? _navExpanded;
  String _libraryName = '';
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
      setState(() {
        _step = '读取「${view.name}」的作品';
        _libraryName = view.name;
      });
      final repo = LibraryRepository(widget.client, view.id)
        ..useUnifiedTags = await widget.store.unifiedTags();
      await repo.load();
      // 系列要逐个读合集，放到后台；详情页的「同系列作品」和系列页会等它
      repo.loadSeries().ignore();
      final services = AppServices(
        client: widget.client,
        store: widget.store,
        repo: repo,
      );
      // 待导入数、想要清单里没看过的数变了就重画红点
      services.imports.status.addListener(_onImports);
      // 导入工具准备好以后（Windows 版）顺便自动查一次订阅演员的新片
      services.imports
          .init()
          .then((_) => autoCheckNewReleases(services))
          .ignore();
      services.wants.data.addListener(_onImports);
      // 想要清单存在 Emby 里：启动时读一次，顺便把已经入库的标掉（读不到只影响想要页，不影响浏览）
      services.wants.reconcile(repo.codeKeys()).catchError((_) {});
      setState(() => _services = services);
    } on EmbyUnreachableException catch (e) {
      // 连不上多半是地址不对（在外面还用着内网地址），回登录页换地址；令牌还在，不用重输密码
      _toLogin('$e。\n在家要用内网地址，在外面要用 Tailscale 地址；只换地址的话密码可以不填。');
    } on EmbyException catch (e) {
      if (e.status == 401) {
        _toLogin('登录已失效，请重新输入密码。');
      } else {
        setState(() => _error = '$e');
      }
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  void _onImports() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _services?.imports.status.removeListener(_onImports);
    _services?.wants.data.removeListener(_onImports);
    super.dispose();
  }

  void _toLogin(String notice) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LoginPage(store: widget.store, notice: notice),
      ),
    );
  }

  Future<void> _reload() async {
    final repo = _services?.repo;
    await repo?.load();
    repo?.loadSeries().ignore();
    // 导入的新片读进来了，想要清单里对应的标为已入库
    if (repo != null) {
      _services?.wants.reconcile(repo.codeKeys()).catchError((_) {});
    }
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
    _Dest.vr => VrPage(key: ValueKey('vr$_homeVersion'), services: s),
    _Dest.settings => SettingsPage(services: s, onReload: _reload),
    _Dest.actors => ActorsPage(
      key: ValueKey('actors$_homeVersion'),
      services: s,
    ),
    _Dest.studios => KeyedSubtree(
      key: ValueKey('studios$_homeVersion'),
      child: s.studiosPage(),
    ),
    _Dest.series => KeyedSubtree(
      key: ValueKey('series$_homeVersion'),
      child: s.seriesPage(),
    ),
    _Dest.wants => WantsPage(services: s),
    _Dest.imports => ImportPage(services: s, onReload: _reload),
  };

  @override
  Widget build(BuildContext context) {
    final s = _services;
    if (s == null) {
      return Scaffold(
        body: Center(
          child: _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EmptyHint(icon: Icons.error_outline, text: _error!),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: _load,
                            child: const Text('重试'),
                          ),
                          OutlinedButton(
                            onPressed: () => _toLogin('换一个服务器地址或账号。'),
                            child: const Text('更换服务器'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BrandMark(size: 44),
                    const SizedBox(height: 22),
                    const SizedBox(
                      width: 120,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _step,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTokens.of(context).muted,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
        ),
      );
    }

    return ExitGuard(
      // 不在首页（Quest 上不在 VR 专区）时，返回先回到默认页；在默认页再按两次才退出
      onBack: () {
        final home = AppPlatform.isQuest ? _Dest.vr : _Dest.home;
        if (_dest == home) return false;
        setState(() => _dest = home);
        return true;
      },
      child: _layout(context, s),
    );
  }

  Widget _layout(BuildContext context, AppServices s) {
    final wide = MediaQuery.sizeOf(context).width >= navBreakpoint;
    if (wide) {
      final imports = s.imports.status.value;
      SideNavItem item(_Dest d) => SideNavItem(
        label: d.label,
        icon: d == _dest ? d.selectedIcon : d.icon,
        selected: d == _dest,
        onTap: () => setState(() => _dest = d),
        badge: switch (d) {
          _Dest.imports => imports?.attention ?? 0,
          _Dest.wants => s.wants.data.value?.unseen ?? 0,
          _ => 0,
        },
      );
      return Scaffold(
        body: Row(
          children: [
            SideNav(
              expanded: _navExpanded ?? MediaQuery.sizeOf(context).width >= 900,
              onToggle: () => setState(() {
                _navExpanded =
                    !(_navExpanded ?? MediaQuery.sizeOf(context).width >= 900);
              }),
              libraryName: _libraryName,
              items: [
                for (final d in _Dest.values)
                  // 导入只在 Windows 上有（要用那里的 JavSP、代理和 Z: 盘）
                  if (d != _Dest.settings &&
                      (d != _Dest.imports || ImportLink.supported))
                    item(d),
              ],
              footer: [item(_Dest.settings)],
            ),
            Expanded(child: _page(s)),
          ],
        ),
      );
    }

    return Scaffold(
      body: _page(s),
      bottomNavigationBar: _TabBar(
        children: [
          for (final d in _mobileDests)
            _TabItem(
              label: d.label,
              icon: d == _dest ? d.selectedIcon : d.icon,
              selected: d == _dest,
              badge: d == _Dest.wants && (s.wants.data.value?.unseen ?? 0) > 0,
              onTap: () => setState(() => _dest = d),
            ),
        ],
      ),
    );
  }
}

/// 手机底栏：比底色高一档、顶上一条细线；不用 Material 的 NavigationBar（那个胶囊指示器太像模板程序）。
/// 选中项图标用强调色、文字加粗，没选中的都是淡色。
class _TabBar extends StatelessWidget {
  const _TabBar({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.lineSoft, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(children: [for (final c in children) Expanded(child: c)]),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Badge(
            isLabelVisible: badge,
            smallSize: 7,
            backgroundColor: const Color(0xFFFF453A),
            child: Icon(icon, size: 22, color: selected ? t.accent : t.muted),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 0.3,
              color: selected ? t.ink : t.muted,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
