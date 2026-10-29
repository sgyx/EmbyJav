import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';
import 'package:localemby/backend/import_tool.dart';
import 'package:localemby/emby/models.dart';
import 'package:localemby/library/avatar_fill.dart';
import 'package:localemby/library/library_repository.dart';
import 'package:localemby/library/wants.dart';
import 'package:localemby/library/work.dart';
import 'package:localemby/platform.dart';
import 'package:localemby/session_store.dart';
import 'package:localemby/ui/actors_page.dart';
import 'package:localemby/ui/app_shell.dart';
import 'package:localemby/ui/avatar_page.dart';
import 'package:localemby/ui/backups_page.dart';
import 'package:localemby/ui/home_page.dart';
import 'package:localemby/ui/library_health_page.dart';
import 'package:localemby/ui/library_browser_page.dart';
import 'package:localemby/ui/login_page.dart';
import 'package:localemby/ui/search_page.dart';
import 'package:localemby/ui/settings_page.dart';
import 'package:localemby/ui/side_nav.dart';
import 'package:localemby/ui/tag_review_page.dart';
import 'package:localemby/ui/theme.dart';
import 'package:localemby/ui/vr_page.dart';
import 'package:localemby/ui/wants_page.dart';
import 'package:localemby/ui/widgets.dart';
import 'package:localemby/ui/work_detail_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 布局冒烟测试：每个页面在手机、小窗口、Mac 默认窗口、Quest 窗口四种尺寸下，
/// 字号 1.0 / 1.15（Quest）/ 1.4（系统大字）都不能出现溢出。
/// 另外按 Quest 跑一遍窄窗口：Quest 上不管多宽都用侧栏布局（ui/widgets.dart 的 useWideLayout），窄的时候也不能挤坏。
/// 网络请求在测试里一律失败（返回 400），页面要能显示出错状态而不是崩掉。
const sizes = [Size(390, 800), Size(640, 480), Size(800, 600), Size(1280, 720)];
const scales = [1.0, 1.15, 1.4];

/// Quest 平面窗口可能的窄尺寸（2026-10-29 实测打开时是手机样式，具体宽度没量到）。
const questSizes = [Size(480, 720), Size(1024, 640)];

Map<String, dynamic> item(
  String id,
  String num, {
  String type = 'Movie',
  // 故意用很长的名字：手机上「同系列：彼女のお姉さんは…」这种长标题溢出过
  List<String> actors = const ['石原希望', 'とても長い名前の女優さんテスト（旧芸名・別名義あり）'],
  List<String> tags = const [
    '苗條',
    '單體作品',
    'スレンダー,主観,単体作品,巨尻',
    'とても長いタグの名前がここに入りますテストテストテスト',
  ],
  bool vr = false,
}) => {
  'Id': id,
  'Name': num,
  'Type': type,
  'OriginalTitle': '【VR】とても長い日本語のタイトルがここに入ります。8K画質×ほぼノーカット×リアルSEXを実現！',
  'ProviderIds': {'num': num},
  'Path': '/v/$num/$num.mp4',
  'People': [
    for (final a in actors) {'Name': a, 'Type': 'Actor', 'Id': 'p-$a'},
  ],
  'Studios': [
    {'Name': 'プレステージ・プレミアム（Prestige Premium Label）'},
  ],
  'TagItems': [
    for (final t in [...tags, if (vr) 'VR']) {'Name': t},
  ],
  'DateCreated': '2026-10-01T00:00:00Z',
  'PremiereDate': '2025-05-01T00:00:00Z',
  'RunTimeTicks': 72000000000,
  'RecursiveItemCount': type == 'Series' ? 3 : null,
  'UserData': {
    'Played': id == '2',
    'PlaybackPositionTicks': id == '3' ? 1e10 : 0,
  },
};

void main() {
  late AppServices services;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final client = EmbyClient(
      server: 'http://127.0.0.1:1',
      deviceId: 't',
      userId: 'u',
      token: 'tk',
    );
    final repo = LibraryRepository(client, 'lib')
      ..works = groupWorks([
        for (var i = 1; i <= 12; i++)
          EmbyItem.fromJson(item('$i', 'ABF-${100 + i}')),
        EmbyItem.fromJson(item('20', 'MDVR-439', vr: true)),
        EmbyItem.fromJson(
          item('21', 'DSVR-047', type: 'Series', vr: true, actors: ['市川まさみ']),
        ),
      ]);
    services = AppServices(client: client, store: SessionStore(), repo: repo);
  });

  final pages = <String, Widget Function(AppServices)>{
    '首页': (s) => HomePage(services: s, onShowAll: (_) {}, onSettings: () {}),
    '片库': (s) => LibraryBrowserPage(services: s, title: '片库'),
    'VR': (s) => VrPage(services: s),
    '演员': (s) => ActorsPage(services: s),
    '演员页': (s) => actorPage(s, '石原希望'),
    '长名字演员页': (s) => actorPage(s, 'とても長い名前の女優さんテスト（旧芸名・別名義あり）'),
    '厂牌': (s) => s.studiosPage(),
    '系列': (s) => s.seriesPage(),
    '详情': (s) => WorkDetailPage(services: s, work: s.repo.works.first),
    'VR 详情': (s) => WorkDetailPage(
      services: s,
      work: s.repo.works.firstWhere((w) => w.isMultiPart),
    ),
    '搜索': (s) => SearchPage(services: s),
    '设置': (s) => SettingsPage(services: s, onReload: () async {}),
    '标签整理': (s) => TagReviewPage(services: s),
    '演员头像': (s) => AvatarPage(services: s, onReload: () async {}),
    '想要（读不到）': (s) => WantsPage(services: s),
    '想要': (s) {
      final long = 'とても長い日本語のタイトルがここに入ります。8K画質×ほぼノーカット×リアルSEXを実現！';
      s.wants.data.value = WantsData(
        items: [
          for (final (i, st) in WantStatus.values.indexed)
            WantItem(
              code: 'ABCDEFG-${1000 + i}',
              title: long,
              actors: ['とても長い名前の女優さんテスト（旧芸名・別名義あり）', '石原希望'],
              date: '2026-10-20',
              source: i == 0 ? '石原希望' : '',
              added: DateTime(2026, 10, 28),
              status: st,
            ),
        ],
        subs: [
          Subscription(
            name: '石原希望',
            since: '2026-08-29',
            lastChecked: DateTime(2026, 10, 28, 20),
          ),
        ],
      );
      return WantsPage(services: s);
    },
    '片库体检': (s) => LibraryHealthPage(
      services: s,
      initialReport: HealthReport(
        folders: 1985,
        files: 9900,
        undoable: '20261028-120000-abcd',
        categories: [
          for (final (id, movable) in [
            ('junk', true),
            ('conflict', true),
            ('promo', false),
          ])
            HealthCategory(
              id: id,
              title: '一个比较长的分类标题，用来看会不会挤出去',
              about: '说明文字说明文字说明文字说明文字说明文字说明文字说明文字说明文字说明文字。',
              movable: movable,
              selectedByDefault: movable,
            ),
        ],
        findings: [
          for (final c in ['junk', 'conflict', 'promo'])
            for (var i = 0; i < 3; i++)
              HealthFinding(
                id: '$c$i',
                category: c,
                path:
                    'dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict-$i.nfo',
                size: 123456789,
                isDir: false,
                note: '应为 PRED-792.mp4',
              ),
        ],
      ),
    ),
    '备份': (s) => BackupsPage(
      services: s,
      initialList: BackupList(
        root: r'Z:\_localemby_backup',
        kinds: [
          for (final id in ['import', 'cleanup', 'series_nfo'])
            BackupKind(
              id: id,
              title: '一个比较长的备份类型标题，看看会不会挤出去',
              about: '说明文字说明文字说明文字说明文字说明文字说明文字说明文字说明文字。',
            ),
        ],
        batches: [
          for (final (kind, undone, undoable, videos) in [
            ('import', false, true, 3),
            ('import', true, false, 0),
            ('cleanup', false, false, 0),
            ('series_nfo', false, false, 0),
          ])
            BackupBatch(
              kind: kind,
              name: kind == 'series_nfo' ? 'all' : '20261028-120000-abcd',
              created: '2026-10-28 12:00:00',
              undone: undone,
              undoable: undoable,
              items: 1234,
              files: 5678,
              size: 98765432100,
              videos: videos,
            ),
        ],
      ),
    ),
    '演员头像检查结果': (s) => AvatarPage(
      services: s,
      onReload: () async {},
      initialSurvey: AvatarSurvey([
        for (final (i, state) in AvatarState.values.indexed)
          AvatarActor(
              id: 'p$i',
              name: 'とても長い名前の女優さんテスト（旧芸名・別名義あり）$i',
              works: 1234,
              hasImage: state != AvatarState.none,
            )
            ..state = state
            ..gfriends = i.isEven ? 'https://x/$i.jpg' : null,
      ]),
    ),
    '登录': (s) => LoginPage(
      store: s.store,
      notice: '连不上 Emby（192.168.1.10:8096）：连接超时。\n在家要用内网地址，在外面要用 Tailscale 地址；只换地址的话密码可以不填。',
    ),
  };

  for (final entry in pages.entries) {
    testWidgets('${entry.key} 不溢出', (tester) async {
      addTearDown(() => AppPlatform.isQuest = false);
      for (final (size, quest) in [
        for (final s in sizes) (s, false),
        for (final s in questSizes) (s, true),
      ]) {
        if (quest != AppPlatform.isQuest) {
          // 从 1280 宽切到 Quest 窄窗口时侧栏有收起动画（208 → 60），只等 200 毫秒会量到动画中途的宽度
          await tester.pumpWidget(const SizedBox());
        }
        AppPlatform.isQuest = quest;
        for (final scale in scales) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          final wide = quest || size.width >= navBreakpoint;
          final page = entry.value(services);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.dark),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              // 宽屏时和真实布局一样带上侧栏，页面实际宽度要减掉它
              home: wide
                  ? Scaffold(
                      body: Row(
                        children: [
                          SideNav(
                            expanded: size.width >= 900,
                            onToggle: () {},
                            libraryName: '视频',
                            items: [
                              for (final l in [
                                '首页',
                                '片库',
                                '演员',
                                '厂牌',
                                '系列',
                                'VR',
                                '想要',
                              ])
                                SideNavItem(
                                  label: l,
                                  icon: Icons.circle_outlined,
                                  selected: l == '首页',
                                  onTap: () {},
                                ),
                            ],
                            footer: [
                              SideNavItem(
                                label: '设置',
                                icon: Icons.settings_outlined,
                                selected: false,
                                onTap: () {},
                              ),
                            ],
                          ),
                          Expanded(child: page),
                        ],
                      ),
                    )
                  : page,
            ),
          );
          // 让网络请求失败、出错状态画出来
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.takeException(),
            isNull,
            reason:
                '${entry.key} ${quest ? 'Quest ' : ''}${size.width.toInt()}×${size.height.toInt()} 字号 $scale',
          );
        }
      }
      addTearDown(tester.view.reset);
    });
  }

  testWidgets('长标题的分段标题、选中的长胶囊不溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const long = '同系列：彼女のお姉さんは巨乳と中出しOKで僕を誘惑する長いタイトル';
    for (final scale in scales) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Column(
                children: [
                  Section(
                    title: long,
                    trailing: '共 12 部',
                    child: const SizedBox(),
                  ),
                  Section(title: long, onMore: () {}, child: const SizedBox()),
                  Wrap(
                    children: [
                      Pill(
                        label: long,
                        selected: true,
                        onTap: () {},
                        onClear: () {},
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Pill(label: long, onTap: () {}, count: 99),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '字号 $scale');
    }
  });

  testWidgets('横版卡片在矮格子里、字放大时不溢出', (tester) async {
    final work = services.repo.works.firstWhere((w) => w.isVr);
    for (final scale in scales) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Center(
              child: SizedBox(
                width: 300,
                height: 300 / 1.22,
                child: WideCard(
                  work: work,
                  client: services.client,
                  subtitle: '石原希望 · 2 段 · 看过',
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '字放大 $scale 倍');
    }
  });
}
