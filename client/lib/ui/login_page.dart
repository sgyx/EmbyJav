import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../session_store.dart';
import 'app_shell.dart';
import 'exit_guard.dart';
import 'theme.dart';
import 'widgets.dart';

/// 登录 / 换服务器地址。
///
/// 在家用内网地址、在外面用 Tailscale 地址，地址一换就连不上，所以这里同时承担「换地址」：
/// 还留着登录令牌时，只改地址、密码不填也能连（同一台 Emby 换个地址访问，令牌照样有效）。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.store, this.notice});

  final SessionStore store;

  /// 为什么来到登录页（连不上、登录失效），显示在标题下面。
  final String? notice;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  List<String> _recent = const [];

  /// 还留着令牌：只换地址时可以不填密码。
  bool _hasToken = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  /// 输入框里不显示 `http://`：用户 2026-10-28 定不要求输入它（连接时 [EmbyClient.normalizeServer] 补上）。
  /// `https://` 留着，那是用户特意写的。
  static String _display(String server) =>
      server.startsWith('http://') ? server.substring(7) : server;

  Future<void> _restore() async {
    final store = widget.store;
    final server = await store.lastServer();
    final user = await store.lastUser();
    final recent = await store.recentServers();
    final token = await store.savedToken();
    if (!mounted) return;
    setState(() {
      if (server != null) _server.text = _display(server);
      if (user != null) _user.text = user;
      _recent = recent;
      _hasToken = token != null;
    });
  }

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_server.text.trim().isEmpty) {
      setState(() => _error = '请填写服务器地址');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = widget.store;
      final client = EmbyClient(
        server: _server.text,
        deviceId: await store.deviceId(),
      );
      final saved = await store.savedToken();
      if (_password.text.isEmpty && saved != null) {
        // 只换地址：用原来的令牌验证一下
        client
          ..userId = saved.userId
          ..token = saved.token;
        try {
          await client.checkSession();
        } on EmbyException catch (e) {
          if (e.status == 401) {
            setState(() => _hasToken = false);
            throw StateError('登录已失效，请输入密码');
          }
          rethrow;
        }
        await store.save(client);
      } else {
        if (_user.text.trim().isEmpty) throw StateError('请填写用户名');
        await client.login(_user.text.trim(), _password.text);
        await store.save(client, userName: _user.text.trim());
      }
      if (!mounted) return;
      // 清掉整个页面栈：从「更换地址」进来时底下还压着用旧地址的界面
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => AppShell(store: widget.store, client: client),
        ),
        (_) => false,
      );
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget field(String label, Widget input) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: t.ink2,
            ),
          ),
          const SizedBox(height: 6),
          input,
        ],
      ),
    );

    final page = Scaffold(
      // 顶部一团很淡的香槟色光晕：登录页没有封面可以做氛围光，用它代替
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.1,
            colors: [t.accentSoft, t.ground.withValues(alpha: 0)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: AutofillGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const BrandMark(size: 34),
                        const SizedBox(width: 12),
                        Text(
                          'EmbyJav',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: t.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),
                    Text('CONNECT', style: eyebrowStyle(t)),
                    const SizedBox(height: 6),
                    Text(
                      '连接 Emby',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '片库和观看记录都在 Emby 上，和 Infuse 等客户端互通。',
                      style: TextStyle(fontSize: 13, color: t.muted),
                    ),
                    if (widget.notice != null) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusSurface,
                          ),
                          border: Border.all(color: t.line),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 16,
                              color: t.ink2,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.notice!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: t.ink2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    field(
                      '服务器地址',
                      TextField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: '100.x.x.x:8096',
                          helperText: '不用写 http://。在家用内网地址，在外面用 Tailscale 地址',
                        ),
                      ),
                    ),
                    // 在家用内网地址、在外面用 Tailscale 地址，最近用过的点一下就填上
                    if (_recent.length > 1 ||
                        (_recent.length == 1 &&
                            EmbyClient.normalizeServer(_server.text) !=
                                _recent.first))
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 14),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final r in _recent)
                              Pill(
                                label: Uri.tryParse(r)?.authority ?? r,
                                selected:
                                    EmbyClient.normalizeServer(_server.text) ==
                                    r,
                                onTap: () =>
                                    setState(() => _server.text = _display(r)),
                              ),
                          ],
                        ),
                      ),
                    field(
                      '用户名',
                      TextField(
                        controller: _user,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                      ),
                    ),
                    field(
                      '密码',
                      TextField(
                        controller: _password,
                        obscureText: true,
                        decoration: InputDecoration(
                          hintText: _hasToken ? '只换地址时可以不填' : null,
                        ),
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _login(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                      onPressed: _busy ? null : _login,
                      child: Text(_busy ? '连接中…' : '登录'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.error
                              .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusControl,
                          ),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 登录页是最底层页面时（启动就要登录、连不上被送回来）也要二次确认退出
    if (!Navigator.of(context).canPop()) return ExitGuard(child: page);
    // 从设置「更换地址」进来：左上角能返回，不换地址就回去
    return Stack(
      children: [
        page,
        const SafeArea(
          child: Padding(padding: EdgeInsets.all(12), child: BackGlassButton()),
        ),
      ],
    );
  }
}
