import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';

/// 播放器层：用 media_kit 播放 Emby 原始文件，并按 Emby 的约定上报进度。
///
/// 上报规则：开始播放报一次 Playing；之后每 10 秒、暂停/继续、拖动后各报一次 Progress；
/// 关闭时报 Stopped。Emby 据此记录续播位置，Infuse 等客户端会读到同一个位置。
class PlaybackSession {
  PlaybackSession(this.client);

  static const progressInterval = Duration(seconds: 10);

  final EmbyClient client;
  final Player player = Player();
  late final VideoController controller = VideoController(player);

  PlaybackTicket? ticket;
  final _subscriptions = <StreamSubscription>[];
  Timer? _timer;
  bool _started = false;
  bool _stopped = false;

  /// 最近一次成功上报的位置和时间，界面上显示，用来确认上报在工作。
  Duration? lastReported;
  DateTime? lastReportedAt;
  String? lastError;
  void Function()? onReport;

  Future<void> open(EmbyItem item) async {
    ticket = await client.playbackInfo(item.id);
    final resume = item.played ? Duration.zero : item.resumePosition;
    await player.open(
      Media(ticket!.url, start: resume > Duration.zero ? resume : null),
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
        player.stream.completed.listen((done) {
          if (done) stop();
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
    if (_started) {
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
