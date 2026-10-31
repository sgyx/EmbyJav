import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// 右侧快速拖动条：片库几千部、演员几百位，手指一下下划太慢。
/// 按住滑块拖、或点轨道某处，直接跳到那里（和 Quest 上 EmbyJav VR 片库的拖动条一样）。
///
/// 滑动时出现、停下 1.5 秒后淡出；桌面上鼠标移到右边也会出现。没出现时不拦触摸，
/// 免得挡住贴着右边的卡片。内容不到两屏不显示：短列表划一下就到底，用不着。
/// 各端共用这一个，所以包住的滚动视图里关掉 Flutter 自带的滚动条（桌面上会多一条）。
class FastScroller extends StatefulWidget {
  const FastScroller({super.key, required this.builder});

  /// 用给的 controller 建滚动视图（CustomScrollView、GridView 都行，竖着滚）。
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  final _controller = ScrollController();
  Timer? _hideTimer;
  bool _shown = false;
  bool _hover = false;
  bool _dragging = false;

  /// 按下时手指离滑块顶边的距离，拖动时保持不变（按住滑块中间拖，滑块不会跳一下）
  double _grab = 0;

  static const _margin = 8.0;
  static const _minThumb = 44.0;

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  bool get _active => _shown || _hover || _dragging;

  void _show() {
    _hideTimer?.cancel();
    if (!_shown) setState(() => _shown = true);
    _hideTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_dragging) setState(() => _shown = false);
    });
  }

  bool _onScroll(ScrollNotification n) {
    // 只认外层竖着滚的；里面横着滚的一排（常合作演员）不算
    if (n.depth == 0 &&
        n.metrics.axis == Axis.vertical &&
        n is ScrollUpdateNotification &&
        _worthIt(n.metrics)) {
      _show();
    }
    return false;
  }

  static bool _worthIt(ScrollMetrics m) =>
      m.hasContentDimensions && m.maxScrollExtent > m.viewportDimension;

  /// 滑块高度和可移动的距离。
  (double thumb, double travel) _geometry(ScrollMetrics m, double height) {
    final track = height - 2 * _margin;
    final total = m.maxScrollExtent + m.viewportDimension;
    final thumb = (track * m.viewportDimension / total).clamp(
      _minThumb,
      track / 2,
    );
    return (thumb, track - thumb);
  }

  void _jumpTo(double y, double height) {
    final m = _controller.position;
    final (_, travel) = _geometry(m, height);
    final f = ((y - _grab - _margin) / travel).clamp(0.0, 1.0);
    _controller.jumpTo(m.minScrollExtent + f * m.maxScrollExtent);
  }

  void _start(double y, double height) {
    final m = _controller.position;
    final (thumb, travel) = _geometry(m, height);
    final top = _margin + travel * (m.pixels / m.maxScrollExtent).clamp(0, 1);
    // 按在滑块上：保持按住的位置；按在轨道别处：滑块中间跳到手指下
    _grab = (y >= top && y <= top + thumb) ? y - top : thumb / 2;
    _hideTimer?.cancel();
    setState(() => _dragging = true);
    _jumpTo(y, height);
  }

  void _end() {
    setState(() => _dragging = false);
    _show();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    // 手指比鼠标粗，按的地方要宽一些
    final hitWidth = touch ? 36.0 : 20.0;

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: false),
            child: widget.builder(context, _controller),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: hitWidth,
          child: LayoutBuilder(
            builder: (context, box) => ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                if (!_controller.hasClients ||
                    !_worthIt(_controller.position)) {
                  return const SizedBox.shrink();
                }
                final m = _controller.position;
                final h = box.maxHeight;
                final (thumb, travel) = _geometry(m, h);
                final top =
                    _margin +
                    travel * (m.pixels / m.maxScrollExtent).clamp(0, 1);
                final wide = _dragging || _hover;
                return MouseRegion(
                  onEnter: (_) => setState(() => _hover = true),
                  onExit: (_) {
                    setState(() => _hover = false);
                    _show();
                  },
                  child: IgnorePointer(
                    ignoring: !_active,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 立刻接手竖向拖动，不和底下的列表抢
                      dragStartBehavior: DragStartBehavior.down,
                      onVerticalDragDown: (d) => _start(d.localPosition.dy, h),
                      onVerticalDragUpdate: (d) =>
                          _jumpTo(d.localPosition.dy, h),
                      onVerticalDragEnd: (_) => _end(),
                      onVerticalDragCancel: _end,
                      child: AnimatedOpacity(
                        opacity: _active ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Stack(
                          children: [
                            Positioned(
                              top: top,
                              right: 3,
                              height: thumb,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: wide ? 8 : 5,
                                decoration: BoxDecoration(
                                  color: _dragging
                                      ? t.accent
                                      : t.muted.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
