import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'emby/emby_client.dart';
import 'session_store.dart';
import 'ui/app_shell.dart';
import 'ui/login_page.dart';

/// 先把界面画出来，再初始化播放器和读取登录状态。
/// 初始化失败时把错误显示在窗口里，而不是停在白屏（Windows 上缺播放器库时就会这样）。
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LocalEmbyApp());
}

class LocalEmbyApp extends StatelessWidget {
  const LocalEmbyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'localemby',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const StartupPage(),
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
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(_step ?? '启动中'),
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
