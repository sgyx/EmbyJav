import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'data_dir_migration.dart';
import 'emby/emby_client.dart';
import 'platform.dart';
import 'session_store.dart';
import 'ui/app_shell.dart';
import 'ui/login_page.dart';
import 'ui/widgets.dart';
import 'ui/window_chrome.dart';
import 'ui/theme.dart';

/// 先把界面画出来，再初始化播放器和读取登录状态。
/// 初始化失败时把错误显示在窗口里，而不是停在白屏（Windows 上缺播放器库时就会这样）。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _DirectHttpOverrides();
  // 改名前的 Windows 版留下的登录信息、设置：在读 SharedPreferences 之前搬过来
  await migrateOldWindowsDirs();
  // 先认出是不是 Quest：决定默认页和界面放大，要在第一帧之前知道。只在安卓上真的去问系统
  await AppPlatform.init();
  runApp(const LocalEmbyApp());
}

/// 封面、头像以前走 Flutter 自带的 `Image.network`（现在是 emby/image_cache.dart 自己下载），它们的 HttpClient 会读环境变量里的代理，
/// 不经过 `EmbyClient._http`。本机代理转发 Tailscale 地址时会偶发 502，所以全局直连。
/// 要访问外网的地方（Gfriends 头像，library/gfriends.dart）自己建 HttpClient 配代理，不要去掉这里。
class _DirectHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';
}

class LocalEmbyApp extends StatelessWidget {
  const LocalEmbyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // 深浅色默认跟随系统，设置页可手动固定；配色与控件风格见 ui/theme.dart
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeSetting,
      builder: (context, mode, home) => MaterialApp(
        title: 'EmbyJav',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        // Quest 的平面窗口离眼睛远、用手柄射线点选，字和控件整体放大一档；
        // 桌面版的窗口标题栏跟着界面配色（ui/window_chrome.dart）
        builder: (context, child) => AppPlatform.isQuest
            ? MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.15)),
                child: child!,
              )
            : WindowChrome(child: child!),
        home: home,
      ),
      child: const StartupPage(),
    );
  }
}

class StartupPage extends StatefulWidget {
  const StartupPage({super.key});

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  final _store = SessionStore();
  String? _step;
  Object? _error;
  StackTrace? _stack;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      setState(() => _step = '初始化播放器');
      MediaKit.ensureInitialized();
      setState(() => _step = '读取登录状态');
      themeModeSetting.value = await _store.themeMode();
      final EmbyClient? client = await _store.restore();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => client == null
              ? LoginPage(store: _store)
              : AppShell(store: _store, client: client),
        ),
      );
    } catch (e, st) {
      setState(() {
        _error = e;
        _stack = st;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error == null) {
      return Scaffold(
        body: Center(
          child: Column(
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
                _step ?? '启动中',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTokens.of(context).muted,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SelectableText(
          '启动失败（步骤：$_step）\n\n$_error\n\n$_stack',
          style: const TextStyle(fontSize: 13),
        ),
      ),
    );
  }
}
