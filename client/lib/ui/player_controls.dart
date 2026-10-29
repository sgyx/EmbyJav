import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../platform.dart';
import '../player/playback_session.dart';
import 'player_prefs.dart';
import 'theme.dart';
import 'widgets.dart';

/// 有鼠标键盘的平台：显示音量条、悬停效果，单击画面暂停。
final bool _desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// 底部控制栏（进度条 + 按钮行）的高度，字幕出现控制栏时要让开这么高。
const _barHeight = 92.0;

enum _Panel { none, speed, subtitle, subtitleStyle, settings }

enum _Swipe { seek, brightness, volume }

/// 左右滑满一屏宽跳多少。按片长比例算的话两小时的片轻轻一滑就是十几分钟，对不准；大跳用进度条。
const _swipeSeekSpan = Duration(minutes: 3);

/// 播放画面 + 自己画的控制层，交互按主流播放器来：
///
/// - 鼠标：移动显示控制栏，停 2.5 秒自动隐藏（暂停时一直显示）；单击画面暂停 / 继续，双击全屏；滚轮调音量。
/// - 触屏：点一下显示 / 隐藏控制栏；双击左右两侧后退 / 前进 10 秒（连点累加），双击中间暂停；长按 2 倍速；
///   左右滑动拖进度（松手才跳，和进度条一样），左半边上下滑调亮度（只有安卓）、右半边上下滑调音量。
/// - 键盘：空格 / K 暂停，← → 10 秒（Shift 60 秒），↑ ↓ 音量，M 静音，F 全屏，Esc 退出全屏，
///   C 字幕开关，[ ] 倍速，Z X 字幕延迟，N 下一段。
/// - 进度条：悬停显示时间，拖动时只移动滑块、松手才跳转（跳转一次约 0.6–1 秒，边拖边跳反而卡）。
///
/// 播放会话由播放页管（多段片每段一个会话），这里只管界面。
class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.session,
    required this.title,
    required this.prefs,
    required this.onPrefs,
    required this.fullscreen,
    required this.onFullscreen,
    this.subtitle,
    this.onNext,
    this.overlay,
  });

  final PlaybackSession session;
  final String title;

  /// 标题下面一行淡色小字（多段片的「第 2 段 / 共 3 段」）。
  final String? subtitle;
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onPrefs;
  final bool fullscreen;
  final VoidCallback onFullscreen;

  /// 多段片还有下一段时才有。
  final VoidCallback? onNext;

  /// 盖在最上面的内容（播放页的「下一段即将开始」「重新播放」）。
  final Widget? overlay;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  PlaybackSession get _s => widget.session;
  Player get _player => widget.session.player;

  final _focus = FocusNode(debugLabel: 'player');
  final _subs = <StreamSubscription>[];

  bool _visible = true;
  Timer? _hideTimer;
  bool _hoverBars = false;
  bool _dragging = false;
  _Panel _panel = _Panel.none;
  bool _touch = !_desktop;
  bool _cover = false;
  bool _remaining = false;

  String? _toast;
  Timer? _toastTimer;
  IconData? _flash;
  Timer? _flashTimer;

  /// 双击两侧快退 / 快进：哪一侧、累计多少秒、最近一次点击的时间。
  int _seekSide = 0;
  int _seekSum = 0;
  DateTime _lastTap = DateTime(0);
  Offset _lastTapPos = Offset.zero;
  Timer? _singleTap;

  double? _rateBeforeHold;
  double _volumeBeforeMute = 100;
  bool _resumeHint = false;
  Timer? _resumeTimer;

  /// 按 C 关掉字幕前用的是哪条，再按 C 恢复。
  VoidCallback? _restoreSubtitle;

  /// 滑动手势：正在调什么、起手时的值、累计滑了多远、当前值（进度是目标位置的毫秒数）。
  _Swipe? _swipe;
  double _swipeFrom = 0;
  double _swipeDelta = 0;
  double _swipeValue = 0;

  /// 窗口亮度（0–1）；null 表示这个平台调不了，左半边上下滑不响应。
  double? _brightness;
  bool _brightnessChanged = false;

  @override
  void initState() {
    super.initState();
    for (final stream in <Stream>[
      _player.stream.playing,
      _player.stream.buffering,
      _player.stream.rate,
      _player.stream.volume,
      _player.stream.tracks,
      _player.stream.track,
      _player.stream.subtitle,
      _player.stream.width,
      _player.stream.height,
    ]) {
      _subs.add(stream.listen((_) => _refresh()));
    }
    _subs.add(
      _player.stream.playing.listen((playing) {
        if (playing) {
          _scheduleHide();
        } else {
          _show(hide: false);
        }
      }),
    );
    if (_s.startedAt > const Duration(seconds: 5)) {
      _resumeHint = true;
      _resumeTimer = Timer(const Duration(seconds: 7), () {
        if (mounted) setState(() => _resumeHint = false);
      });
    }
    _scheduleHide();
    AppPlatform.brightness().then((v) => _brightness = v);
  }

  @override
  void dispose() {
    // 亮度只在播放页里有效，回到别的页面还给系统
    if (_brightnessChanged) AppPlatform.setBrightness(null);
    for (final s in _subs) {
      s.cancel();
    }
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _flashTimer?.cancel();
    _singleTap?.cancel();
    _resumeTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // ── 控制栏显示 / 隐藏 ──────────────────────────────────────────

  void _show({bool hide = true}) {
    if (!_visible) setState(() => _visible = true);
    if (hide) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      if (_player.state.playing &&
          _panel == _Panel.none &&
          !_hoverBars &&
          !_dragging) {
        setState(() => _visible = false);
      }
    });
  }

  void _hideNow() {
    _hideTimer?.cancel();
    if (_panel == _Panel.none) setState(() => _visible = false);
  }

  void _openPanel(_Panel p) {
    setState(() => _panel = _panel == p ? _Panel.none : p);
    _show();
  }

  void _closePanel() {
    setState(() => _panel = _Panel.none);
    _scheduleHide();
  }

  // ── 提示 ────────────────────────────────────────────────────

  void _say(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _flashIcon(IconData icon) {
    _flashTimer?.cancel();
    setState(() => _flash = icon);
    _flashTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  // ── 操作 ────────────────────────────────────────────────────

  Future<void> _togglePlay({bool flash = true}) async {
    final playing = _player.state.playing;
    if (flash) {
      _flashIcon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
    }
    await _player.playOrPause();
  }

  Future<void> _seekBy(Duration delta) async {
    final dur = _player.state.duration;
    var target = _player.state.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (dur > Duration.zero && target > dur) target = dur;
    await _s.seek(target);
  }

  Future<void> _seekTo(Duration target) => _s.seek(target);

  Future<void> _setVolume(double v, {bool save = false}) async {
    v = v.clamp(0, 100).toDouble();
    await _s.setVolume(v);
    if (save) widget.onPrefs(widget.prefs.copyWith(volume: v));
  }

  Future<void> _volumeBy(double delta) async {
    final v = (_player.state.volume + delta).clamp(0, 100).toDouble();
    await _setVolume(v, save: true);
    _say('音量 ${v.round()}%');
  }

  Future<void> _toggleMute() async {
    final v = _player.state.volume;
    if (v > 0) {
      _volumeBeforeMute = v;
      await _setVolume(0);
      _say('静音');
    } else {
      final back = _volumeBeforeMute > 0 ? _volumeBeforeMute : 100.0;
      await _setVolume(back);
      _say('音量 ${back.round()}%');
    }
  }

  Future<void> _setRate(double rate) async {
    await _s.setRate(rate);
    _say(rate == 1 ? '正常速度' : '${rateLabel(rate)} 倍速');
  }

  bool get _subtitleOn =>
      _s.activeExternal != null || _player.state.track.subtitle.id != 'no';

  Future<void> _toggleSubtitle() async {
    if (_subtitleOn) {
      final ext = _s.activeExternal;
      final track = _player.state.track.subtitle;
      _restoreSubtitle = ext != null
          ? () => _s.selectExternal(ext)
          : () => _s.selectEmbedded(track);
      await _s.disableSubtitles();
      _say('字幕已关闭');
      return;
    }
    final restore = _restoreSubtitle;
    if (restore != null) {
      restore();
    } else {
      final externals = _s.ticket?.externalSubtitles ?? const [];
      final embedded = _s.embeddedSubtitles;
      if (externals.isNotEmpty) {
        await _s.selectExternal(externals.first);
      } else if (embedded.isNotEmpty) {
        await _s.selectEmbedded(embedded.first);
      } else {
        _say('这部片没有字幕');
        return;
      }
    }
    _say('字幕已打开');
  }

  Future<void> _delayBy(int ms) async {
    final d = _s.subtitleDelay + Duration(milliseconds: ms);
    await _s.setSubtitleDelay(d);
    _say('字幕延迟 ${_delayText(d)}');
  }

  // ── 指针 / 手势 ────────────────────────────────────────────────

  void _onTapUp(TapUpDetails d, Size box) {
    final now = DateTime.now();
    final quick = now.difference(_lastTap) < const Duration(milliseconds: 300);
    final near = (d.localPosition - _lastTapPos).distance < 80;
    _lastTap = now;
    _lastTapPos = d.localPosition;
    _focus.requestFocus();

    if (!_touch) {
      if (_panel != _Panel.none) {
        _closePanel();
        return;
      }
      // 鼠标：单击立刻暂停 / 继续（不等双击判定，不然点了要等 0.3 秒才停）；
      // 第二下来了就把刚才那次撤回，改成切换全屏，和 YouTube、PotPlayer 一样
      if (quick && near) {
        _togglePlay(flash: false);
        widget.onFullscreen();
      } else {
        _togglePlay();
      }
      return;
    }

    // 触屏：两侧双击快退 / 快进，连点累加；单击要等一下，确认不是双击
    final third = box.width / 3;
    final side = d.localPosition.dx < third
        ? -1
        : d.localPosition.dx > box.width - third
        ? 1
        : 0;
    final continuing =
        _seekSide != 0 &&
        side == _seekSide &&
        now.difference(_lastTap) < const Duration(milliseconds: 700);
    if ((quick && near) || continuing) {
      _singleTap?.cancel();
      if (side == 0) {
        _togglePlay();
        return;
      }
      if (side != _seekSide) _seekSum = 0;
      _seekSide = side;
      _seekSum += 10;
      _seekBy(Duration(seconds: 10 * side));
      setState(() {});
      _singleTap = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _seekSide = 0);
        _seekSum = 0;
      });
      return;
    }
    _singleTap?.cancel();
    _singleTap = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      if (_panel != _Panel.none) {
        _closePanel();
      } else if (_visible) {
        _hideNow();
      } else {
        _show();
      }
    });
  }

  void _onLongPressStart() {
    if (!_touch || !_player.state.playing) return;
    _rateBeforeHold = _player.state.rate;
    _s.setRate(2.0);
    setState(() {});
  }

  void _onLongPressEnd() {
    final before = _rateBeforeHold;
    if (before == null) return;
    _rateBeforeHold = null;
    _s.setRate(before);
    setState(() {});
  }

  void _onSwipeStart(_Swipe? kind, DragStartDetails d) {
    // 只认手指：鼠标拖动多半是想拖窗口，桌面上有键盘和进度条
    if (kind == null || d.kind != PointerDeviceKind.touch) return;
    final double from;
    switch (kind) {
      case _Swipe.seek:
        if (_player.state.duration <= Duration.zero) return;
        from = _player.state.position.inMilliseconds.toDouble();
      case _Swipe.brightness:
        final b = _brightness;
        if (b == null) return;
        from = b;
      case _Swipe.volume:
        from = _player.state.volume;
    }
    _singleTap?.cancel();
    _hideTimer?.cancel();
    setState(() {
      _swipe = kind;
      _swipeFrom = from;
      _swipeValue = from;
      _swipeDelta = 0;
      // 控制栏让开，滑动时画面中间只留读数
      if (_panel == _Panel.none) _visible = false;
    });
  }

  /// 上下滑：左半边亮度、右半边音量。贴着上下边缘起手的多半是拉通知栏 / 回桌面，不接。
  _Swipe? _verticalKind(DragStartDetails d, Size box) {
    final pad = MediaQuery.paddingOf(context);
    final y = d.localPosition.dy;
    if (y < pad.top + 40 || y > box.height - pad.bottom - 40) return null;
    return d.localPosition.dx < box.width / 2 ? _Swipe.brightness : _Swipe.volume;
  }

  void _onSwipeUpdate(DragUpdateDetails d, Size box) {
    final kind = _swipe;
    if (kind == null) return;
    switch (kind) {
      case _Swipe.seek:
        _swipeDelta += d.delta.dx / box.width;
        final dur = _player.state.duration.inMilliseconds;
        final span = min(_swipeSeekSpan.inMilliseconds, dur);
        setState(() {
          _swipeValue = (_swipeFrom + _swipeDelta * span).clamp(0, dur).toDouble();
        });
      case _Swipe.brightness:
        // 滑过画面高度的七成从最暗到最亮，不用滑满整屏
        _swipeDelta -= d.delta.dy / (box.height * 0.7);
        final v = (_swipeFrom + _swipeDelta).clamp(0.0, 1.0);
        setState(() => _swipeValue = v);
        _brightness = v;
        _brightnessChanged = true;
        AppPlatform.setBrightness(v);
      case _Swipe.volume:
        _swipeDelta -= d.delta.dy / (box.height * 0.7);
        final v = (_swipeFrom + _swipeDelta * 100).clamp(0.0, 100.0);
        setState(() => _swipeValue = v);
        _setVolume(v);
    }
  }

  void _onSwipeEnd({bool cancel = false}) {
    final kind = _swipe;
    if (kind == null) return;
    setState(() => _swipe = null);
    switch (kind) {
      case _Swipe.seek:
        if (!cancel && (_swipeValue - _swipeFrom).abs() >= 1000) {
          _seekTo(Duration(milliseconds: _swipeValue.round()));
        }
      case _Swipe.brightness:
        break;
      case _Swipe.volume:
        _setVolume(_swipeValue, save: true);
    }
    // 暂停时控制栏本来一直显示，滑完放回来
    if (!_player.state.playing) _show(hide: false);
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent && _panel == _Panel.none) {
      _volumeBy(e.scrollDelta.dy < 0 ? 5 : -5);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final repeat = e is KeyRepeatEvent;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    // 能长按连发的键：方向键（快进、音量）、字幕延迟
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final sign = k == LogicalKeyboardKey.arrowLeft ? -1 : 1;
      final secs = shift ? 60 : 10;
      _seekBy(Duration(seconds: sign * secs));
      _say('${sign < 0 ? '后退' : '前进'} $secs 秒');
      _show();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      _volumeBy(k == LogicalKeyboardKey.arrowUp ? 5 : -5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyZ || k == LogicalKeyboardKey.keyX) {
      _delayBy(k == LogicalKeyboardKey.keyZ ? -100 : 100);
      return KeyEventResult.handled;
    }
    if (repeat) return KeyEventResult.handled;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyF) {
      widget.onFullscreen();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (_panel != _Panel.none) {
        _closePanel();
      } else if (widget.fullscreen) {
        widget.onFullscreen();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyC) {
      _toggleSubtitle();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.bracketLeft || k == LogicalKeyboardKey.bracketRight) {
      _setRate(stepRate(_player.state.rate, k == LogicalKeyboardKey.bracketLeft ? -1 : 1));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyN && widget.onNext != null) {
      widget.onNext!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ── 界面 ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final st = _player.state;
    final cursorHidden = !_visible && !_touch && st.playing;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerDown: (e) {
          final touch = e.kind == PointerDeviceKind.touch;
          if (touch != _touch) setState(() => _touch = touch);
        },
        onPointerHover: (_) => _show(),
        child: MouseRegion(
          cursor: cursorHidden ? SystemMouseCursors.none : MouseCursor.defer,
          child: LayoutBuilder(
            builder: (context, c) => _stack(context, c.biggest),
          ),
        ),
      ),
    );
  }

  Widget _stack(BuildContext context, Size box) {
    final t = AppTokens.of(context);
    final st = _player.state;
    final video = videoRectIn(box, st.width, st.height, cover: _cover);
    final pad = MediaQuery.paddingOf(context);
    final lift = _visible ? _barHeight + pad.bottom + 8 : 0.0;
    var lines = st.subtitle;
    // 改字幕样式时画面上正好没字幕，就放一行示例，边改边看
    if (_panel == _Panel.subtitleStyle && lines.every((l) => l.trim().isEmpty)) {
      lines = const ['字幕样式预览 Subtitle Preview'];
    }
    final hold = _rateBeforeHold != null;

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        Video(
          controller: _s.controller,
          controls: NoVideoControls,
          fit: _cover ? BoxFit.cover : BoxFit.contain,
          subtitleViewConfiguration: const SubtitleViewConfiguration(
            visible: false,
          ),
        ),
        SubtitleOverlay(
          lines: lines,
          style: widget.prefs.subtitle,
          video: video,
          box: box,
          lift: lift,
        ),
        // 手势层：在控制栏下面，点到按钮时不会触发
        Positioned.fill(
          child: Listener(
            onPointerSignal: _desktop ? _onPointerSignal : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _onTapUp(d, box),
              onLongPressStart: (_) => _onLongPressStart(),
              onLongPressEnd: (_) => _onLongPressEnd(),
              onLongPressCancel: _onLongPressEnd,
              onHorizontalDragStart: (d) => _onSwipeStart(_Swipe.seek, d),
              onHorizontalDragUpdate: (d) => _onSwipeUpdate(d, box),
              onHorizontalDragEnd: (_) => _onSwipeEnd(),
              onHorizontalDragCancel: () => _onSwipeEnd(cancel: true),
              onVerticalDragStart: (d) =>
                  _onSwipeStart(_verticalKind(d, box), d),
              onVerticalDragUpdate: (d) => _onSwipeUpdate(d, box),
              onVerticalDragEnd: (_) => _onSwipeEnd(),
              onVerticalDragCancel: () => _onSwipeEnd(cancel: true),
            ),
          ),
        ),
        if (st.buffering)
          const Center(
            child: SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Color(0xE6FFFFFF),
              ),
            ),
          ),
        // 单击暂停 / 继续时画面中间闪一下图标
        Center(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _flash == null ? 0 : 1,
              duration: const Duration(milliseconds: 160),
              child: _RoundBadge(
                size: 72,
                child: Icon(
                  _flash ?? Icons.play_arrow_rounded,
                  size: 40,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
        if (_seekSide != 0)
          Align(
            alignment: Alignment(_seekSide * 0.7, 0),
            child: IgnorePointer(
              child: _RoundBadge(
                size: 92,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _seekSide < 0
                          ? Icons.fast_rewind_rounded
                          : Icons.fast_forward_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                    Text(
                      '$_seekSum 秒',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_touch) _centerButtons(st),
        if (_swipe != null)
          Center(child: IgnorePointer(child: _swipeReadout(st))),
        _topBar(context, t, pad),
        _bottomBar(context, t, pad, box),
        if (hold)
          Positioned(
            top: pad.top + 72,
            left: 0,
            right: 0,
            child: const Center(
              child: _Chip(
                icon: Icons.fast_forward_rounded,
                text: '2 倍速播放中',
              ),
            ),
          ),
        if (_toast != null)
          Positioned(
            top: pad.top + 72,
            left: 0,
            right: 0,
            child: Center(child: _Chip(text: _toast!)),
          ),
        if (_resumeHint) _resumeChip(t, pad),
        if (_panel != _Panel.none) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _closePanel,
            ),
          ),
          _panelView(context, box, pad),
        ],
        ?widget.overlay,
      ],
    );
  }

  /// 滑动时画面中间的读数：进度显示目标时间和差多少，亮度 / 音量显示一条刻度。
  Widget _swipeReadout(PlayerState st) {
    final Widget body;
    if (_swipe == _Swipe.seek) {
      final target = Duration(milliseconds: _swipeValue.round());
      final delta = Duration(milliseconds: (_swipeValue - _swipeFrom).round());
      final hours = st.duration.inHours > 0;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${formatClock(target, forceHours: hours)} / ${formatClock(st.duration)}',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              fontFeatures: tabular,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${delta.isNegative ? '' : '+'}${formatClock(delta)}',
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xB3FFFFFF),
              fontFeatures: tabular,
            ),
          ),
        ],
      );
    } else {
      final brightness = _swipe == _Swipe.brightness;
      final level = brightness ? _swipeValue : _swipeValue / 100;
      body = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            brightness
                ? Icons.brightness_6_rounded
                : level == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            color: Colors.white,
            size: 22,
          ),
          const SizedBox(width: 12),
          Container(
            width: 120,
            height: 4,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: const Color(0x4DFFFFFF),
              borderRadius: BorderRadius.circular(4),
            ),
            child: FractionallySizedBox(
              widthFactor: level.clamp(0.0, 1.0),
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 40,
            child: Text(
              '${(level * 100).round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                color: Colors.white,
                fontFeatures: tabular,
              ),
            ),
          ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
      ),
      child: body,
    );
  }

  Widget _centerButtons(PlayerState st) => Center(
    child: _fade(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CircleButton(
            icon: Icons.replay_10_rounded,
            size: 52,
            onTap: () => _seekBy(const Duration(seconds: -10)),
          ),
          const SizedBox(width: 36),
          _CircleButton(
            icon: st.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 68,
            iconSize: 40,
            onTap: () => _togglePlay(flash: false),
          ),
          const SizedBox(width: 36),
          _CircleButton(
            icon: Icons.forward_10_rounded,
            size: 52,
            onTap: () => _seekBy(const Duration(seconds: 10)),
          ),
        ],
      ),
    ),
  );

  Widget _fade(Widget child) => IgnorePointer(
    ignoring: !_visible,
    child: AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: child,
    ),
  );

  Widget _topBar(BuildContext context, AppTokens t, EdgeInsets pad) {
    final error = _s.lastError;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: _fade(
        MouseRegion(
          onEnter: (_) => _hoverBars = true,
          onExit: (_) => _hoverBars = false,
          child: Container(
            padding: EdgeInsets.fromLTRB(
              12 + pad.left,
              10 + pad.top,
              12 + pad.right,
              28,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xB3000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: [
                const BackGlassButton(),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      if (widget.subtitle != null)
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xB3FFFFFF),
                          ),
                        ),
                    ],
                  ),
                ),
                if (error != null)
                  _BarIcon(
                    icon: Icons.cloud_off_rounded,
                    tooltip: error,
                    color: const Color(0xFFFFB37A),
                    onTap: () => _openPanel(_Panel.settings),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(
    BuildContext context,
    AppTokens t,
    EdgeInsets pad,
    Size box,
  ) {
    final st = _player.state;
    final narrow = box.width < 560;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: _fade(
        MouseRegion(
          onEnter: (_) => _hoverBars = true,
          onExit: (_) {
            _hoverBars = false;
            _scheduleHide();
          },
          child: Container(
            padding: EdgeInsets.fromLTRB(
              12 + pad.left,
              32,
              12 + pad.right,
              6 + pad.bottom,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xCC000000)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SeekBar(
                  player: _player,
                  accent: t.accent,
                  touch: _touch,
                  onSeek: _seekTo,
                  onDragging: (v) {
                    _dragging = v;
                    if (v) {
                      _show(hide: false);
                    } else {
                      _scheduleHide();
                    }
                  },
                ),
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      // 触屏时暂停和快进快退在画面中间，底栏不重复
                      if (!_touch)
                        _BarIcon(
                          icon: st.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          tooltip: st.playing ? '暂停（空格）' : '播放（空格）',
                          size: 30,
                          onTap: () => _togglePlay(flash: false),
                        ),
                      if (!_touch && !narrow) ...[
                        _BarIcon(
                          icon: Icons.replay_10_rounded,
                          tooltip: '后退 10 秒（←）',
                          onTap: () => _seekBy(const Duration(seconds: -10)),
                        ),
                        _BarIcon(
                          icon: Icons.forward_10_rounded,
                          tooltip: '前进 10 秒（→）',
                          onTap: () => _seekBy(const Duration(seconds: 10)),
                        ),
                      ],
                      if (widget.onNext != null)
                        _BarIcon(
                          icon: Icons.skip_next_rounded,
                          tooltip: '下一段（N）',
                          onTap: widget.onNext!,
                        ),
                      if (_desktop && !_touch && !narrow) _volume(t, st),
                      const SizedBox(width: 6),
                      // 时间吃掉中间的空白，右边的按钮靠右；窄屏时时间被挤到省略
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _timeLabel(),
                        ),
                      ),
                      _TextBarButton(
                        label: rateLabel(st.rate),
                        tooltip: '倍速（[ ]）',
                        highlight: (st.rate - 1).abs() > 0.001,
                        accent: t.accent,
                        onTap: () => _openPanel(_Panel.speed),
                      ),
                      _BarIcon(
                        icon: _subtitleOn
                            ? Icons.subtitles_rounded
                            : Icons.subtitles_off_outlined,
                        tooltip: '字幕与音轨（C 开关字幕）',
                        onTap: () => _openPanel(_Panel.subtitle),
                      ),
                      _BarIcon(
                        icon: Icons.tune_rounded,
                        tooltip: '画面与播放信息',
                        onTap: () => _openPanel(_Panel.settings),
                      ),
                      _BarIcon(
                        icon: widget.fullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        tooltip: widget.fullscreen ? '退出全屏（F）' : '全屏（F）',
                        size: 28,
                        onTap: widget.onFullscreen,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _volume(AppTokens t, PlayerState st) {
    final v = st.volume;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _BarIcon(
          icon: v == 0
              ? Icons.volume_off_rounded
              : v < 50
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
          tooltip: '静音（M）',
          onTap: _toggleMute,
        ),
        SizedBox(
          width: 88,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              activeTrackColor: Colors.white,
              inactiveTrackColor: const Color(0x4DFFFFFF),
              thumbColor: Colors.white,
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: v.clamp(0, 100).toDouble(),
              max: 100,
              onChanged: (x) => _setVolume(x),
              onChangeEnd: (x) => _setVolume(x, save: true),
            ),
          ),
        ),
      ],
    );
  }

  Widget _timeLabel() => GestureDetector(
    onTap: () => setState(() => _remaining = !_remaining),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: StreamBuilder<Duration>(
        stream: _player.stream.position,
        initialData: _player.state.position,
        builder: (_, snap) {
          final pos = snap.data ?? Duration.zero;
          final dur = _player.state.duration;
          final hours = dur.inHours > 0;
          final left = _remaining
              ? formatClock(pos - dur, forceHours: hours)
              : formatClock(pos, forceHours: hours);
          return Text(
            '$left / ${formatClock(dur)}',
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xE6FFFFFF),
              fontFeatures: tabular,
            ),
          );
        },
      ),
    ),
  );

  Widget _resumeChip(AppTokens t, EdgeInsets pad) => Positioned(
    left: 16 + pad.left,
    bottom: _barHeight + pad.bottom + 16,
    child: _Chip(
      text: '已从 ${formatClock(_s.startedAt)} 继续播放',
      action: '从头播放',
      accent: t.accent,
      onAction: () {
        _seekTo(Duration.zero);
        setState(() => _resumeHint = false);
      },
    ),
  );

  // ── 面板 ────────────────────────────────────────────────────

  Widget _panelView(BuildContext context, Size box, EdgeInsets pad) {
    final width = min(340.0, box.width - 24);
    final maxHeight = max(160.0, box.height - _barHeight - pad.vertical - 72);
    final (title, body, back) = switch (_panel) {
      _Panel.speed => ('倍速', _speedPanel(), null),
      _Panel.subtitle => ('字幕与音轨', _subtitlePanel(), null),
      _Panel.subtitleStyle => ('字幕样式', _stylePanel(), _Panel.subtitle),
      _Panel.settings => ('画面与播放信息', _settingsPanel(), null),
      _Panel.none => ('', const SizedBox.shrink(), null),
    };
    return Positioned(
      right: 12 + pad.right,
      bottom: _barHeight + pad.bottom + 4,
      width: width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: _PanelShell(
          title: title,
          onBack: back == null ? null : () => setState(() => _panel = back),
          onClose: _closePanel,
          child: body,
        ),
      ),
    );
  }

  Widget _speedPanel() {
    final rate = _player.state.rate;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final r in playbackRates.reversed)
          _OptionRow(
            label: r == 1 ? '1.0x（正常）' : rateLabel(r),
            selected: (r - rate).abs() < 0.001,
            onTap: () {
              _setRate(r);
              _closePanel();
            },
          ),
      ],
    );
  }

  Widget _subtitlePanel() {
    final externals = _s.ticket?.externalSubtitles ?? const [];
    final embedded = _s.embeddedSubtitles;
    final current = _player.state.track.subtitle;
    final audios = _s.audioTracks;
    final currentAudio = _player.state.track.audio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _SectionLabel('字幕'),
        _OptionRow(
          label: '关闭',
          selected: _s.activeExternal == null && current.id == 'no',
          onTap: _s.disableSubtitles,
        ),
        for (final s in externals)
          _OptionRow(
            label: '外挂：${s.label}',
            selected: _s.activeExternal?.index == s.index,
            onTap: () => _s.selectExternal(s),
          ),
        for (final tr in embedded)
          _OptionRow(
            label: '内嵌：${tr.title ?? tr.language ?? '轨道 ${tr.id}'}',
            selected: _s.activeExternal == null && current.id == tr.id,
            onTap: () => _s.selectEmbedded(tr),
          ),
        if (externals.isEmpty && embedded.isEmpty)
          const _Hint('这部片没有字幕轨道（-C 版的字幕多半烧在画面里）'),
        const _SectionLabel('字幕延迟'),
        _Stepper(
          value: _delayText(_s.subtitleDelay),
          hint: '字幕比声音早就往后调（Z / X）',
          onMinus: () => _delayBy(-100),
          onPlus: () => _delayBy(100),
          onReset: _s.subtitleDelay == Duration.zero
              ? null
              : () => _s.setSubtitleDelay(Duration.zero),
        ),
        _OptionRow(
          label: '字幕样式',
          trailing: Icons.chevron_right_rounded,
          onTap: () => setState(() => _panel = _Panel.subtitleStyle),
        ),
        if (audios.length > 1) ...[
          const _SectionLabel('音轨'),
          for (final a in audios)
            _OptionRow(
              label: [
                a.title ?? a.language ?? '音轨 ${a.id}',
                if (a.title != null && a.language != null) a.language!,
                if (a.channels != null) a.channels!,
              ].join(' · '),
              selected: currentAudio.id == a.id,
              onTap: () => _s.selectAudio(a),
            ),
        ],
      ],
    );
  }

  Widget _stylePanel() {
    final style = widget.prefs.subtitle;
    void set(SubtitleStyle s) =>
        widget.onPrefs(widget.prefs.copyWith(subtitle: s));
    Widget chips<T>(
      List<(T, String)> options,
      T current,
      void Function(T) pick,
    ) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (v, label) in options)
          Pill(label: label, selected: v == current, onTap: () => pick(v)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _SectionLabel('字号'),
        chips(SubtitleStyle.sizes, style.scale, (v) => set(style.copyWith(scale: v))),
        const _SectionLabel('颜色'),
        Wrap(
          spacing: 10,
          children: [
            for (final (c, label) in SubtitleStyle.colors)
              _Swatch(
                color: Color(c),
                label: label,
                selected: c == style.color,
                onTap: () => set(style.copyWith(color: c)),
              ),
          ],
        ),
        const _SectionLabel('效果'),
        chips(
          [for (final e in SubtitleEdge.values) (e, e.label)],
          style.edge,
          (v) => set(style.copyWith(edge: v)),
        ),
        const _SectionLabel('位置'),
        chips(SubtitleStyle.bottoms, style.bottom, (v) => set(style.copyWith(bottom: v))),
        const SizedBox(height: 8),
        _OptionRow(
          label: '粗体',
          selected: style.bold,
          checkbox: true,
          onTap: () => set(style.copyWith(bold: !style.bold)),
        ),
        if (style != const SubtitleStyle())
          _OptionRow(
            label: '恢复默认',
            onTap: () => set(const SubtitleStyle()),
          ),
      ],
    );
  }

  Widget _settingsPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const _SectionLabel('画面'),
      Wrap(
        spacing: 6,
        children: [
          Pill(
            label: '适应窗口',
            selected: !_cover,
            onTap: () => setState(() => _cover = false),
          ),
          Pill(
            label: '铺满裁边',
            selected: _cover,
            onTap: () => setState(() => _cover = true),
          ),
        ],
      ),
      const _SectionLabel('播放信息'),
      _PlaybackInfo(session: _s),
      if (_desktop) ...[
        const _SectionLabel('快捷键'),
        const _Hint(
          '空格 暂停　← → 10 秒（Shift 60 秒）　↑ ↓ 音量　M 静音\n'
          'F 全屏　C 字幕　[ ] 倍速　Z X 字幕延迟　N 下一段\n'
          '单击画面暂停，双击全屏，滚轮调音量',
        ),
      ],
    ],
  );
}

String _delayText(Duration d) {
  final s = d.inMilliseconds / 1000;
  if (s == 0) return '0 秒';
  return '${s > 0 ? '+' : ''}${s.toStringAsFixed(1)} 秒';
}

/// 进度条：已缓冲、已播放、悬停时间。拖动时只移动滑块，松手才跳转；
/// 跳转后在播放位置追上之前一直显示目标位置，滑块不会先弹回去再跳过来。
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.player,
    required this.accent,
    required this.onSeek,
    required this.onDragging,
    this.touch = false,
  });

  final Player player;
  final Color accent;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<bool> onDragging;
  final bool touch;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  final _subs = <StreamSubscription>[];
  double? _hover;
  double? _drag;
  Duration? _pending;
  Timer? _pendingTimer;

  Player get _p => widget.player;

  @override
  void initState() {
    super.initState();
    _subs
      ..add(_p.stream.position.listen(_onPosition))
      ..add(_p.stream.buffer.listen((_) => _refresh()))
      ..add(_p.stream.duration.listen((_) => _refresh()));
  }

  void _onPosition(Duration pos) {
    final pending = _pending;
    if (pending != null && (pos - pending).abs() < const Duration(seconds: 2)) {
      _pending = null;
    }
    _refresh();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _pendingTimer?.cancel();
    super.dispose();
  }

  double _fraction(double dx, double width) => (dx / width).clamp(0.0, 1.0);

  void _commit(double f) {
    final dur = _p.state.duration;
    if (dur <= Duration.zero) return;
    final target = dur * f;
    _pending = target;
    _pendingTimer?.cancel();
    // 万一位置一直没追上（跳转失败），2.5 秒后回到真实位置
    _pendingTimer = Timer(const Duration(milliseconds: 2500), () {
      _pending = null;
      _refresh();
    });
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final dur = _p.state.duration;
    final ms = max(1, dur.inMilliseconds);
    final pos = _pending ?? _p.state.position;
    final played = _drag ?? (pos.inMilliseconds / ms).clamp(0.0, 1.0);
    final buffered = (_p.state.buffer.inMilliseconds / ms).clamp(0.0, 1.0);
    final active = _hover != null || _drag != null;
    final thick = active ? 6.0 : 4.0;
    final tip = _drag ?? _hover;

    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) => setState(() => _hover = _fraction(e.localPosition.dx, w)),
          onExit: (_) => setState(() => _hover = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _commit(_fraction(d.localPosition.dx, w)),
            onHorizontalDragStart: (d) {
              widget.onDragging(true);
              setState(() => _drag = _fraction(d.localPosition.dx, w));
            },
            onHorizontalDragUpdate: (d) =>
                setState(() => _drag = _fraction(d.localPosition.dx, w)),
            onHorizontalDragEnd: (_) {
              final f = _drag;
              setState(() => _drag = null);
              widget.onDragging(false);
              if (f != null) _commit(f);
            },
            onHorizontalDragCancel: () {
              setState(() => _drag = null);
              widget.onDragging(false);
            },
            child: SizedBox(
              height: 26,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    height: thick,
                    decoration: BoxDecoration(
                      color: const Color(0x33FFFFFF),
                      borderRadius: BorderRadius.circular(thick),
                    ),
                  ),
                  _bar(w * buffered, thick, const Color(0x59FFFFFF)),
                  if (_hover != null && _drag == null)
                    _bar(w * _hover!, thick, const Color(0x26FFFFFF)),
                  _bar(w * played, thick, widget.accent),
                  if (active || widget.touch)
                    Positioned(
                      left: w * played - (active ? 7 : 5),
                      child: Container(
                        width: active ? 14 : 10,
                        height: active ? 14 : 10,
                        decoration: BoxDecoration(
                          color: widget.accent,
                          shape: BoxShape.circle,
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                  if (tip != null && dur > Duration.zero)
                    Positioned(
                      left: (w * tip - 36).clamp(0.0, max(0.0, w - 72)),
                      bottom: 22,
                      child: SizedBox(
                        width: 72,
                        child: Center(
                          child: _Chip(
                            text: formatClock(dur * tip),
                            dense: true,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _bar(double width, double height, Color color) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    width: max(0.0, width),
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height),
    ),
  );
}

/// 播放信息：直传格式、分辨率、编码、硬解方式、进度上报情况。排查「卡」「不同步」时先看这里。
class _PlaybackInfo extends StatefulWidget {
  const _PlaybackInfo({required this.session});

  final PlaybackSession session;

  @override
  State<_PlaybackInfo> createState() => _PlaybackInfoState();
}

class _PlaybackInfoState extends State<_PlaybackInfo> {
  String? _codec;
  String? _hwdec;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final codec = await widget.session.mpvProperty('video-codec');
    final hwdec = await widget.session.mpvProperty('hwdec-current');
    if (!mounted) return;
    setState(() {
      _codec = codec;
      _hwdec = hwdec;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final st = s.player.state;
    final ticket = s.ticket;
    final at = s.lastReportedAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final rows = <(String, String)>[
      if (ticket != null)
        (
          '文件',
          '直传 ${ticket.container.toUpperCase()} · ${(ticket.size / 1024 / 1024 / 1024).toStringAsFixed(2)} GB',
        ),
      if (st.width != null) ('画面', '${st.width}×${st.height}'),
      if (_codec != null)
        ('编码', _codec!.split(' ').first.toUpperCase()),
      if (_hwdec != null)
        ('解码', _hwdec == 'no' || _hwdec!.isEmpty ? '软件解码' : '硬件解码（$_hwdec）'),
      (
        '进度上报',
        s.lastReported == null
            ? '还没有上报'
            : '${formatClock(s.lastReported!)}（${two(at!.hour)}:${two(at.minute)}:${two(at.second)}）',
      ),
      if (s.lastError != null) ('问题', s.lastError!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    k,
                    style: const TextStyle(fontSize: 12.5, color: Color(0x99FFFFFF)),
                  ),
                ),
                Expanded(
                  child: Text(
                    v,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xE6FFFFFF),
                      fontFeatures: tabular,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ── 小控件 ───────────────────────────────────────────────────

class _BarIcon extends StatelessWidget {
  const _BarIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 24,
    this.color = Colors.white,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: tooltip,
    icon: Icon(icon, size: size, color: color),
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    padding: EdgeInsets.zero,
  );
}

class _TextBarButton extends StatelessWidget {
  const _TextBarButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    required this.accent,
    this.highlight = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Color accent;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: highlight ? accent : Colors.white,
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    this.size = 52,
    this.iconSize = 30,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: _RoundBadge(
      size: size,
      child: Icon(icon, size: iconSize, color: Colors.white),
    ),
  );
}

class _RoundBadge extends StatelessWidget {
  const _RoundBadge({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: Color(0x80000000),
      shape: BoxShape.circle,
    ),
    alignment: Alignment.center,
    child: child,
  );
}

/// 画面上的小提示条（音量、倍速、续播位置、进度条上的时间）。
class _Chip extends StatelessWidget {
  const _Chip({
    required this.text,
    this.icon,
    this.action,
    this.onAction,
    this.accent,
    this.dense = false,
  });

  final String text;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  final Color? accent;
  final bool dense;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 8 : 14,
      vertical: dense ? 3 : 8,
    ),
    decoration: BoxDecoration(
      color: const Color(0xCC161616),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
        ],
        Text(
          text,
          style: TextStyle(
            fontSize: dense ? 12 : 13,
            color: Colors.white,
            fontFeatures: tabular,
          ),
        ),
        if (action != null) ...[
          const SizedBox(width: 10),
          GestureDetector(
            onTap: onAction,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Text(
                action!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: accent ?? Colors.white,
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _PanelShell extends StatelessWidget {
  const _PanelShell({
    required this.title,
    required this.child,
    required this.onClose,
    this.onBack,
  });

  final String title;
  final Widget child;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Glass(
    radius: AppTokens.radiusFloating,
    // 压在画面上，比平时的毛玻璃更不透明，免得亮画面把字冲淡
    color: const Color(0xE0141414),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Row(
            children: [
              if (onBack != null)
                _BarIcon(
                  icon: Icons.chevron_left_rounded,
                  tooltip: '返回',
                  onTap: onBack!,
                )
              else
                const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              _BarIcon(
                icon: Icons.close_rounded,
                tooltip: '关闭（Esc）',
                size: 20,
                onTap: onClose,
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: child,
          ),
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 11.5,
        color: Color(0x99FFFFFF),
        letterSpacing: 0.5,
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, height: 1.6, color: Color(0x99FFFFFF)),
    ),
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.trailing,
    this.checkbox = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final IconData? trailing;

  /// 开关型（粗体）：选中显示勾，没选显示空框。
  final bool checkbox;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return HoverSurface(
      onTap: onTap,
      radius: AppTokens.radiusControl,
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: checkbox
                  ? Icon(
                      selected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 18,
                      color: selected ? t.accent : const Color(0x99FFFFFF),
                    )
                  : selected
                  ? Icon(Icons.check_rounded, size: 18, color: t.accent)
                  : null,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: selected ? Colors.white : const Color(0xD9FFFFFF),
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (trailing != null)
              Icon(trailing, size: 18, color: const Color(0x99FFFFFF)),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.hint,
    required this.onMinus,
    required this.onPlus,
    this.onReset,
  });

  final String value;
  final String hint;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          _BarIcon(icon: Icons.remove_rounded, tooltip: '提前 0.1 秒（Z）', onTap: onMinus),
          SizedBox(
            width: 78,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                color: Colors.white,
                fontFeatures: tabular,
              ),
            ),
          ),
          _BarIcon(icon: Icons.add_rounded, tooltip: '推后 0.1 秒（X）', onTap: onPlus),
          const Spacer(),
          if (onReset != null)
            TextButton(onPressed: onReset, child: const Text('归零')),
        ],
      ),
      _Hint(hint),
    ],
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            width: 30,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? t.accent : const Color(0x33FFFFFF),
                width: selected ? 2 : 1,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        ),
      ),
    );
  }
}
