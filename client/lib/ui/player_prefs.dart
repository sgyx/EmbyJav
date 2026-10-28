import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../session_store.dart';

/// 字幕边缘效果。主流播放器默认是描边：压在亮画面上也看得清，又不像底框那样挡画面。
enum SubtitleEdge {
  outline('描边'),
  box('底框'),
  shadow('阴影');

  const SubtitleEdge(this.label);
  final String label;
}

/// 字幕样式：本机记住，所有片子通用。字号按画面高度换算，窗口大小变了字跟着缩放。
class SubtitleStyle {
  const SubtitleStyle({
    this.scale = 1.0,
    this.color = 0xFFFFFFFF,
    this.edge = SubtitleEdge.outline,
    this.bottom = 0.06,
    this.bold = false,
  });

  /// 字号档位（相对「中」的倍数）。
  final double scale;

  /// 文字颜色（ARGB）。
  final int color;
  final SubtitleEdge edge;

  /// 字幕底边离画面底边的距离，占画面高度的比例。
  final double bottom;
  final bool bold;

  static const sizes = [(0.8, '小'), (1.0, '中'), (1.25, '大'), (1.5, '特大')];

  /// 白、黄是影视字幕的两种传统颜色；另给两种淡色，画面偏白时用。
  static const colors = [
    (0xFFFFFFFF, '白'),
    (0xFFFFE45C, '黄'),
    (0xFF8FE3F0, '青'),
    (0xFFFFB8CC, '粉'),
  ];

  static const bottoms = [(0.02, '贴底'), (0.06, '默认'), (0.12, '偏上'), (0.2, '更高')];

  SubtitleStyle copyWith({
    double? scale,
    int? color,
    SubtitleEdge? edge,
    double? bottom,
    bool? bold,
  }) => SubtitleStyle(
    scale: scale ?? this.scale,
    color: color ?? this.color,
    edge: edge ?? this.edge,
    bottom: bottom ?? this.bottom,
    bold: bold ?? this.bold,
  );

  Map<String, Object> toJson() => {
    'scale': scale,
    'color': color,
    'edge': edge.name,
    'bottom': bottom,
    'bold': bold,
  };

  /// 认不出的字段用默认值：以后加了选项，旧版本存的设置照样能读。
  factory SubtitleStyle.fromJson(Map<String, dynamic> json) {
    const d = SubtitleStyle();
    return SubtitleStyle(
      scale: (json['scale'] as num?)?.toDouble() ?? d.scale,
      color: (json['color'] as num?)?.toInt() ?? d.color,
      edge: SubtitleEdge.values.firstWhere(
        (e) => e.name == json['edge'],
        orElse: () => d.edge,
      ),
      bottom: (json['bottom'] as num?)?.toDouble() ?? d.bottom,
      bold: json['bold'] as bool? ?? d.bold,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle && jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// 播放器偏好：字幕样式和音量。倍速、字幕延迟不记：倍速每次从 1.0 开始是主流播放器的习惯，
/// 字幕延迟每部片不一样。
class PlayerPrefs {
  const PlayerPrefs({this.subtitle = const SubtitleStyle(), this.volume = 100});

  final SubtitleStyle subtitle;

  /// 0–100。
  final double volume;

  PlayerPrefs copyWith({SubtitleStyle? subtitle, double? volume}) =>
      PlayerPrefs(subtitle: subtitle ?? this.subtitle, volume: volume ?? this.volume);

  String encode() => jsonEncode({'subtitle': subtitle.toJson(), 'volume': volume});

  static PlayerPrefs decode(String? raw) {
    if (raw == null || raw.isEmpty) return const PlayerPrefs();
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return PlayerPrefs(
        subtitle: json['subtitle'] is Map<String, dynamic>
            ? SubtitleStyle.fromJson(json['subtitle'] as Map<String, dynamic>)
            : const SubtitleStyle(),
        volume: ((json['volume'] as num?)?.toDouble() ?? 100).clamp(0, 100).toDouble(),
      );
    } catch (_) {
      return const PlayerPrefs();
    }
  }

  static Future<PlayerPrefs> load(SessionStore store) async =>
      decode(await store.playerPrefs());

  Future<void> save(SessionStore store) => store.savePlayerPrefs(encode());
}

/// 主流播放器的倍速档位。
const playbackRates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];

/// 倍速的显示：1.0 显示「倍速」，其余显示「1.5x」「0.75x」。
String rateLabel(double rate) {
  if ((rate - 1).abs() < 0.001) return '倍速';
  final s = rate.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return '${s.endsWith('.') ? s.substring(0, s.length - 1) : s}x';
}

/// 快捷键 [ ] 在档位间上下移一档；不在档位上的倍速（长按 2x 之类）就近取。
double stepRate(double current, int step) {
  var i = 0;
  for (var k = 0; k < playbackRates.length; k++) {
    if ((playbackRates[k] - current).abs() < (playbackRates[i] - current).abs()) {
      i = k;
    }
  }
  return playbackRates[(i + step).clamp(0, playbackRates.length - 1)];
}

/// 播放时间：不到一小时显示 `12:34`，否则 `1:02:03`，和主流播放器一致。
String formatClock(Duration d, {bool forceHours = false}) {
  final neg = d.isNegative;
  d = d.abs();
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  final body = h > 0 || forceHours ? '$h:$mm:$ss' : '$mm:$ss';
  return neg ? '-$body' : body;
}

/// 画面在播放区里实际占的矩形（按比例缩放、居中）。字幕要贴着画面底边排，而不是窗口底边。
Rect videoRectIn(Size box, int? width, int? height, {bool cover = false}) {
  if (width == null || height == null || width <= 0 || height <= 0) {
    return Offset.zero & box;
  }
  final sx = box.width / width;
  final sy = box.height / height;
  final scale = cover ? max(sx, sy) : min(sx, sy);
  final w = width * scale;
  final h = height * scale;
  return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
}

/// 自己画的字幕：media_kit 自带的字幕只有固定的半透明底框，调不了描边、位置。
/// [lift] 是控制栏出现时要让开的高度，字幕跟着往上挪，不被进度条挡住。
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({
    super.key,
    required this.lines,
    required this.style,
    required this.video,
    required this.box,
    this.lift = 0,
  });

  final List<String> lines;
  final SubtitleStyle style;

  /// 画面在播放区里的位置（[videoRectIn]）。
  final Rect video;
  final Size box;
  final double lift;

  @override
  Widget build(BuildContext context) {
    final text = [
      for (final l in lines)
        if (l.trim().isNotEmpty) l.trim(),
    ].join('\n');
    // 「中」= 画面高度的 5%（1080p 全屏约 54px），太小的窗口不低于 13px
    final fontSize = max(13.0, video.height * 0.05 * style.scale);
    final color = Color(style.color);
    final base = TextStyle(
      fontSize: fontSize,
      height: 1.3,
      color: color,
      fontWeight: style.bold ? FontWeight.w700 : FontWeight.w500,
      letterSpacing: 0.2,
      shadows: style.edge == SubtitleEdge.shadow
          ? [
              Shadow(
                color: const Color(0xE6000000),
                blurRadius: fontSize * 0.18,
                offset: Offset(0, fontSize * 0.06),
              ),
              Shadow(
                color: const Color(0x99000000),
                blurRadius: fontSize * 0.4,
              ),
            ]
          : null,
    );
    Widget label(TextStyle s) => Text(text, textAlign: TextAlign.center, style: s);
    Widget body = switch (style.edge) {
      // 描边：底下一层只画黑色轮廓，上面一层正常填色；单层 stroke 会把字本身也描粗
      SubtitleEdge.outline => Stack(
        children: [
          label(
            base.copyWith(
              color: null,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = max(2.0, fontSize * 0.11)
                ..strokeJoin = StrokeJoin.round
                ..color = const Color(0xF0000000),
            ),
          ),
          label(base),
        ],
      ),
      SubtitleEdge.box => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(fontSize * 0.18),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: fontSize * 0.4,
            vertical: fontSize * 0.08,
          ),
          child: label(base),
        ),
      ),
      SubtitleEdge.shadow => label(base),
    };
    // 画面下沿到窗口底边的距离 + 设置的高度；控制栏出现时至少要让开控制栏
    final fromBottom = max(
      box.height - video.bottom + video.height * style.bottom,
      lift,
    );
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      left: video.left + video.width * 0.06,
      right: box.width - video.right + video.width * 0.06,
      bottom: fromBottom,
      child: IgnorePointer(
        child: text.isEmpty ? const SizedBox.shrink() : Center(child: body),
      ),
    );
  }
}
