import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../emby/emby_client.dart';
import '../player/playback_session.dart';
import '../session_store.dart';
import 'player_controls.dart';
import 'player_prefs.dart';
import 'theme.dart';
import 'widgets.dart';
import 'window_chrome.dart';

/// 播放列表里的一项：单段片只有一项；多段片是各段（Emby 剧集的集），按顺序播。
class PlayerPart {
  const PlayerPart(this.itemId, {this.label});

  final String itemId;

  /// 「第 2 段」；单段片为 null。
  final String? label;
}

/// 播放页：画面和控制层在 [PlayerView]，这里管播放会话的生命周期、多段片接着播、全屏、偏好的读写。
/// 不管 App 是深色还是浅色，播放页固定用深色：画面四周是黑边，浅色控件会很刺眼。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.client,
    required this.title,
    required this.parts,
    this.index = 0,
    this.fromStart = false,
  });

  final EmbyClient client;
  final String title;
  final List<PlayerPart> parts;

  /// 从第几段开始。
  final int index;

  /// 从头播放，忽略 Emby 记录的续播位置（只对第一段生效，后面的段按各自的进度）。
  final bool fromStart;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _store = SessionStore();
  PlayerPrefs _prefs = const PlayerPrefs();
  PlaybackSession? _session;
  late int _index = widget.index;
  String? _error;
  bool _ready = false;
  bool _fullscreen = false;

  /// 这一段播完了：最后一段显示「重新播放」；还有下一段时倒数几秒自动接着播。
  bool _ended = false;
  int? _countdown;
  Timer? _countdownTimer;

  static const _nextDelay = 5;

  @override
  void initState() {
    super.initState();
    // 桌面版标题栏换成黑色，和播放页的黑底连成一片（ui/window_chrome.dart）。
    // 放到下一帧：在 build 过程里改它会让标题栏那边在同一帧里重建，Flutter 会报错
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => windowChromeOverride.value = Colors.black,
    );
    _start();
  }

  Future<void> _start() async {
    _prefs = await PlayerPrefs.load(_store);
    await _open(_index, fromStart: widget.fromStart);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// 打开某一段。每段一个播放会话：上一段先报 Stopped 再开下一段，Emby 里各段的进度互不干扰。
  Future<void> _open(int index, {bool fromStart = false}) async {
    _countdownTimer?.cancel();
    final old = _session;
    setState(() {
      _index = index;
      _session = null;
      _ready = false;
      _ended = false;
      _countdown = null;
      _error = null;
    });
    await old?.dispose();
    if (!mounted) return;
    final session = PlaybackSession(widget.client)
      ..onReport = _refresh
      ..onCompleted = _onCompleted;
    _session = session;
    try {
      final item = await widget.client.item(widget.parts[index].itemId);
      await session.setVolume(_prefs.volume);
      await session.open(item, fromStart: fromStart);
      if (!mounted || _session != session) return;
      setState(() => _ready = true);
    } on VideoTooLargeException catch (e) {
      if (mounted && _session == session) await _tooLarge(e);
    } catch (e) {
      if (mounted && _session == session) setState(() => _error = '$e');
    }
  }

  /// 画面太大放不动：说明原因后直接退出播放页，不留在一个空的播放页上。
  Future<void> _tooLarge(VideoTooLargeException e) async {
    final k = (e.width / 1000).round();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('这台电脑放不了这部片'),
        content: Text(
          '画面是 ${e.width}×${e.height}（约 ${k}K），在这台电脑上播放会把显存用光、'
          '导致程序直接退出。\n\nVR 片请在 Quest 上看。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).maybePop();
  }

  bool get _hasNext => _index + 1 < widget.parts.length;

  void _onCompleted() {
    if (!mounted) return;
    setState(() => _ended = true);
    if (!_hasNext) return;
    setState(() => _countdown = _nextDelay);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      final left = (_countdown ?? 0) - 1;
      if (left <= 0) {
        timer.cancel();
        _open(_index + 1);
      } else {
        setState(() => _countdown = left);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = null);
  }

  void _savePrefs(PlayerPrefs prefs) {
    setState(() => _prefs = prefs);
    prefs.save(_store);
  }

  Future<void> _toggleFullscreen() async {
    final on = !_fullscreen;
    setState(() => _fullscreen = on);
    // 桌面是整个窗口全屏，手机是横屏沉浸（media_kit 自带的实现）
    await (on ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _session?.dispose();
    if (_fullscreen) defaultExitNativeFullscreen();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => windowChromeOverride.value = null,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(builder: _build),
    );
  }

  Widget _build(BuildContext context) {
    final session = _session;
    final part = widget.parts[_index];
    final multi = widget.parts.length > 1;
    final subtitle = multi
        ? '${part.label ?? '第 ${_index + 1} 段'} / 共 ${widget.parts.length} 段'
        : null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null
          ? _Simple(
              child: EmptyHint(icon: Icons.error_outline, text: _error!),
            )
          : !_ready || session == null
          ? const _Simple(
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          : PlayerView(
              key: ObjectKey(session),
              session: session,
              title: widget.title,
              subtitle: subtitle,
              prefs: _prefs,
              onPrefs: _savePrefs,
              fullscreen: _fullscreen,
              onFullscreen: _toggleFullscreen,
              onNext: _hasNext ? () => _open(_index + 1) : null,
              overlay: _ended ? _endCard(context) : null,
            ),
    );
  }

  Widget _endCard(BuildContext context) {
    final t = AppTokens.of(context);
    final next = _hasNext ? widget.parts[_index + 1] : null;
    final countdown = _countdown;
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x99000000),
        child: Center(
          child: Glass(
            color: const Color(0xE6141414),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    next == null
                        ? '已经看完了'
                        : countdown != null
                        ? '$countdown 秒后播放${next.label ?? '下一段'}'
                        : '接下来：${next.label ?? '下一段'}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (next != null && countdown != null)
                        OutlinedButton(
                          onPressed: _cancelCountdown,
                          child: const Text('取消'),
                        )
                      else
                        OutlinedButton.icon(
                          icon: const Icon(Icons.replay_rounded, size: 18),
                          label: const Text('重新播放'),
                          onPressed: () => _open(_index, fromStart: true),
                        ),
                      const SizedBox(width: 10),
                      if (next != null)
                        FilledButton.icon(
                          icon: const Icon(Icons.skip_next_rounded, size: 20),
                          label: const Text('立即播放'),
                          onPressed: () => _open(_index + 1),
                        )
                      else
                        FilledButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          child: const Text('返回'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 还没开始播（加载中、出错）时的页面：只有返回按钮和中间的内容。
class _Simple extends StatelessWidget {
  const _Simple({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        Positioned.fill(child: child),
        const Positioned(top: 10, left: 12, child: BackGlassButton()),
      ],
    ),
  );
}
