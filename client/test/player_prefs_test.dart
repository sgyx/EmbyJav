import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/ui/player_prefs.dart';

void main() {
  test('倍速显示：1.0 显示「倍速」，其余去掉多余的 0', () {
    expect(rateLabel(1.0), '倍速');
    expect(rateLabel(1.5), '1.5x');
    expect(rateLabel(0.75), '0.75x');
    expect(rateLabel(2.0), '2x');
  });

  test('[ ] 按档位上下移，到头不越界，不在档位上的就近取', () {
    expect(stepRate(1.0, 1), 1.25);
    expect(stepRate(1.0, -1), 0.75);
    expect(stepRate(3.0, 1), 3.0);
    expect(stepRate(0.5, -1), 0.5);
    expect(stepRate(1.9, 1), 3.0);
  });

  test('时间：不到一小时不带小时，片长超过一小时时补上小时', () {
    expect(formatClock(const Duration(seconds: 75)), '01:15');
    expect(formatClock(const Duration(hours: 2, minutes: 3, seconds: 4)), '2:03:04');
    expect(formatClock(const Duration(seconds: 75), forceHours: true), '0:01:15');
    expect(formatClock(const Duration(seconds: -75)), '-01:15');
  });

  test('画面区域：按比例居中；铺满时超出播放区', () {
    final fit = videoRectIn(const Size(1000, 1000), 1920, 1080);
    expect(fit.width, 1000);
    expect(fit.height, closeTo(562.5, 0.01));
    expect(fit.top, closeTo(218.75, 0.01));
    final cover = videoRectIn(const Size(1000, 1000), 1920, 1080, cover: true);
    expect(cover.height, 1000);
    expect(cover.left, lessThan(0));
    // 还没拿到分辨率时就是整个播放区
    expect(videoRectIn(const Size(300, 200), null, null), const Rect.fromLTWH(0, 0, 300, 200));
  });

  test('偏好读写：存了再读一样；坏数据、缺字段用默认值', () {
    const prefs = PlayerPrefs(
      subtitle: SubtitleStyle(
        scale: 1.25,
        color: 0xFFFFE45C,
        edge: SubtitleEdge.box,
        bottom: 0.12,
        bold: true,
      ),
      volume: 42,
    );
    final back = PlayerPrefs.decode(prefs.encode());
    expect(back.subtitle, prefs.subtitle);
    expect(back.volume, 42);

    expect(PlayerPrefs.decode(null).volume, 100);
    expect(PlayerPrefs.decode('不是 JSON').subtitle, const SubtitleStyle());
    final partial = PlayerPrefs.decode('{"subtitle":{"edge":"以后才有的效果"},"volume":250}');
    expect(partial.subtitle.edge, SubtitleEdge.outline);
    expect(partial.volume, 100);
  });
}
