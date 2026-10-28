import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';

/// 播放器层：用 media_kit 播放 Emby 原始文件，并按 Emby 的约定上报进度。
///
/// 上报规则：开始播放报一次 Playing；之后每 10 秒、暂停/继续、拖动后各报一次 Progress；
/// 关闭时报 Stopped。Emby 据此记录续播位置，Infuse 等客户端会读到同一个位置。
///
/// 字幕两类来源：视频文件里内嵌的轨道由播放器自己识别；视频旁边的外挂字幕（同名 `.srt`）
/// 直传播放时播放器看不到，要从 Emby 取地址单独加载。文件加载完成后自动挂上一条外挂字幕，
/// 优先中文或 Emby 标记为默认的那条。
class PlaybackSession {
  PlaybackSession(this.client) {
    // 画面输出必须在 open 之前建好：建了控制器，media_kit 的 open 才会等画面输出准备完再加载文件。
    // 以前等播放页画 Video 组件时才建，Windows 上 mpv 先加载文件、找不到画面输出就关掉视频轨，
    // 结果只有声音、黑屏（Mac 上碰巧赶得上）。
    controller = VideoController(player);
  }

  static const progressInterval = Duration(seconds: 10);

  final EmbyClient client;
  final Player player = Player();
  late final VideoController controller;

  PlaybackTicket? ticket;
  final _subscriptions = <StreamSubscription>[];
  Timer? _timer;
  bool _started = false;
  bool _stopped = false;

  /// 外挂字幕在播放器轨道列表里的标题前缀，用来和内嵌轨道区分。
  static const externalTitlePrefix = '外挂：';

  /// 当前选中的外挂字幕；选内嵌轨道或关闭字幕时为 null。
  ExternalSubtitle? activeExternal;
  bool _subtitleInitialized = false;

  /// 最近一次成功上报的位置和时间，界面上显示，用来确认上报在工作。
  Duration? lastReported;
  DateTime? lastReportedAt;
  String? lastError;
  void Function()? onReport;

  /// 播放到结尾、已经上报 Stopped 之后调用。多段片由播放页决定是否接着播下一段。
  void Function()? onCompleted;

  /// 这次从哪里开始播（续播位置；从头播为 0），播放页据此提示「从 xx 继续」。
  Duration startedAt = Duration.zero;

  /// 字幕延迟（正数 = 字幕晚出现）。只对这一次播放有效：每部片的时间轴偏差不一样，不记住。
  Duration subtitleDelay = Duration.zero;

  /// 这台设备能放的最大画面（宽 × 高，像素数）；null 表示不限。
  ///
  /// Windows 上放超过这个大小的片（8K VR）会把核显的显存用光，Flutter 渲染引擎分配不到显存时
  /// 直接终止整个程序（引擎里的 FATAL，Dart 接不住），所以只能在打开之前拦下来。
  /// 档位按 2026-10-29 在 Iris Xe 上实测定的，见 docs/conventions/pitfalls.md。
  static int? maxVideoPixels = Platform.isWindows ? _windowsMaxPixels : null;
  static const _windowsMaxPixels = 4096 * 2160;

  Future<void> open(EmbyItem item, {bool fromStart = false}) async {
    ticket = await client.playbackInfo(item.id);
    final t = ticket!;
    final limit = maxVideoPixels;
    if (limit != null && t.videoWidth * t.videoHeight > limit) {
      throw VideoTooLargeException(t.videoWidth, t.videoHeight);
    }
    final resume = fromStart || item.played
        ? Duration.zero
        : item.resumePosition;
    startedAt = resume;
    await player.open(
      Media(ticket!.url, start: resume > Duration.zero ? resume : null),
    );

    // 外挂字幕要等文件加载出时长后再挂，否则播放器会丢掉这次加载。
    _subscriptions.add(
      player.stream.duration.listen((duration) {
        if (!_subtitleInitialized && duration > Duration.zero) {
          _subtitleInitialized = true;
          _loadDefaultSubtitle();
        }
      }),
    );

    _subscriptions
      ..add(
        player.stream.playing.listen((playing) {
          if (!_started && playing) {
            _started = true;
            _report(() => client.reportStart(ticket!, player.state.position));
          } else if (_started) {
            _report(
              () => client.reportProgress(
                ticket!,
                player.state.position,
                paused: !playing,
                event: playing ? 'unpause' : 'pause',
              ),
            );
          }
        }),
      )
      ..add(
        player.stream.completed.listen((done) async {
          if (!done || _stopped) return;
          await stop();
          onCompleted?.call();
        }),
      )
      ..add(player.stream.error.listen((e) => lastError = e));

    _timer = Timer.periodic(progressInterval, (_) {
      if (_started && !_stopped) {
        _report(
          () => client.reportProgress(
            ticket!,
            player.state.position,
            paused: !player.state.playing,
          ),
        );
      }
    });
  }

  Future<void> seek(Duration position) async {
    await player.seek(position);
    // 播完（已报 Stopped）后再拖动不上报：这次播放会话在 Emby 那边已经结束了
    if (_started && !_stopped) {
      _report(
        () => client.reportProgress(
          ticket!,
          position,
          paused: !player.state.playing,
          event: 'timeupdate',
        ),
      );
    }
  }

  /// 倍速。Emby 的进度上报不带倍速，续播只认位置，不用另外处理。
  Future<void> setRate(double rate) => player.setRate(rate);

  /// 音量 0–100（mpv 的刻度）。
  Future<void> setVolume(double volume) =>
      player.setVolume(volume.clamp(0, 100).toDouble());

  /// 视频文件里的音轨（不含 auto / no）。只有一条时播放页不显示音轨选择。
  List<AudioTrack> get audioTracks => [
    for (final t in player.state.tracks.audio)
      if (t.id != 'auto' && t.id != 'no') t,
  ];

  Future<void> selectAudio(AudioTrack track) async {
    await player.setAudioTrack(track);
    onReport?.call();
  }

  Future<void> setSubtitleDelay(Duration delay) async {
    subtitleDelay = delay;
    await _mpv?.setProperty(
      'sub-delay',
      (delay.inMilliseconds / 1000).toStringAsFixed(3),
    );
    onReport?.call();
  }

  /// 读 mpv 属性（播放信息面板用：实际用的硬解方式、编码）。取不到返回 null。
  Future<String?> mpvProperty(String name) async {
    try {
      return await _mpv?.getProperty(name);
    } catch (_) {
      return null;
    }
  }

  /// media_kit 没有直接暴露的设置（字幕延迟等）要走 mpv 属性，只有原生实现有。
  NativePlayer? get _mpv => player.platform is NativePlayer
      ? player.platform as NativePlayer
      : null;

  Future<void> _loadDefaultSubtitle() async {
    final externals = ticket?.externalSubtitles ?? const [];
    if (externals.isEmpty) return;
    final preferred = externals.firstWhere(
      (s) => s.isChinese,
      orElse: () => externals.firstWhere(
        (s) => s.isDefault,
        orElse: () => externals.first,
      ),
    );
    await selectExternal(preferred);
  }

  /// 视频文件里内嵌的字幕轨道（不含 auto/no 和已加载的外挂字幕）。
  List<SubtitleTrack> get embeddedSubtitles => [
    for (final t in player.state.tracks.subtitle)
      if (t.id != 'auto' &&
          t.id != 'no' &&
          !t.uri &&
          !t.data &&
          !(t.title ?? '').startsWith(externalTitlePrefix))
        t,
  ];

  /// 当前字幕轨道的显示名。
  String get currentSubtitleLabel {
    if (activeExternal != null) return activeExternal!.label;
    final t = player.state.track.subtitle;
    if (t.id == 'no') return '关闭';
    if (t.id == 'auto') return '自动';
    return t.title ?? t.language ?? '轨道 ${t.id}';
  }

  Future<void> selectExternal(ExternalSubtitle subtitle) async {
    await player.setSubtitleTrack(
      SubtitleTrack.uri(
        subtitle.url,
        title: '$externalTitlePrefix${subtitle.label}',
        language: subtitle.language,
      ),
    );
    activeExternal = subtitle;
    onReport?.call();
  }

  Future<void> selectEmbedded(SubtitleTrack track) async {
    await player.setSubtitleTrack(track);
    activeExternal = null;
    onReport?.call();
  }

  Future<void> disableSubtitles() async {
    await player.setSubtitleTrack(SubtitleTrack.no());
    activeExternal = null;
    onReport?.call();
  }

  Future<void> _report(Future<void> Function() call) async {
    final position = player.state.position;
    try {
      await call();
      lastReported = position;
      lastReportedAt = DateTime.now();
      lastError = null;
    } catch (e) {
      lastError = '上报失败：$e';
    }
    onReport?.call();
  }

  /// 停止播放并上报最终位置；页面关闭时调用。
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _timer?.cancel();
    final position = player.state.position;
    if (_started && ticket != null) {
      await _report(() => client.reportStopped(ticket!, position));
    }
    await player.pause();
  }

  Future<void> dispose() async {
    await stop();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await player.dispose();
  }
}

/// 画面太大、这台设备放不动（见 [PlaybackSession.maxVideoPixels]）。还没开始播，没有上报任何进度。
class VideoTooLargeException implements Exception {
  const VideoTooLargeException(this.width, this.height);

  final int width;
  final int height;

  @override
  String toString() => '画面 $width×$height 太大，这台设备放不动';
}
