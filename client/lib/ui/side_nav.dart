import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

class SideNavItem {
  const SideNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  /// 大于 0 时图标右上角显示红点（导入页：有新下载等着处理）。
  final int badge;
}

/// 左侧导航：离窗口边缘留一圈空、圆角的面板，可以收成只剩图标的窄条。
/// 悬停和选中都只铺一层淡色，选中项的图标用强调色；不用 Material 的指示条和水波纹。
class SideNav extends StatelessWidget {
  const SideNav({
    super.key,
    required this.expanded,
    required this.onToggle,
    required this.libraryName,
    required this.items,
    required this.footer,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final String libraryName;
  final List<SideNavItem> items;
  final List<SideNavItem> footer;

  static const expandedWidth = 208.0;
  static const collapsedWidth = 60.0;

  static const _padding = 8.0;
  static const _border = 1.0;

  /// 完全展开时面板里面的宽度。Container 会把边框也算进内边距，漏掉它的话永远达不到、文字永远不显示（2026-10-28 出过）。
  static const _innerExpanded = expandedWidth - 2 * (_padding + _border);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: expanded ? expandedWidth : collapsedWidth,
      margin: const EdgeInsets.fromLTRB(10, 10, 0, 10),
      padding: const EdgeInsets.symmetric(horizontal: _padding, vertical: 12),
      // 比底色高一档的安静面板：深色里靠色阶分开，浅色里是纸上的一张白卡，投影很淡
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusPanel),
        border: Border.all(color: t.lineSoft, width: _border),
        boxShadow: [
          BoxShadow(
            color: t.shadow.withValues(alpha: t.shadow.a * 0.35),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRect(
        // 宽度动画进行中，按「现在实际有多宽」决定显示文字还是只显示图标；
        // 只看 expanded 的话，展开 / 收起的那 220ms 里文字排在窄面板里会溢出
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = expanded && box.maxWidth >= _innerExpanded - 0.5;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  expanded: wide,
                  libraryName: libraryName,
                  onToggle: onToggle,
                ),
                const SizedBox(height: 18),
                for (final item in items) _NavTile(item: item, expanded: wide),
                const Spacer(),
                Container(
                  height: 0.8,
                  margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  color: t.lineSoft,
                ),
                for (final item in footer) _NavTile(item: item, expanded: wide),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.expanded,
    required this.libraryName,
    required this.onToggle,
  });

  final bool expanded;
  final String libraryName;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    // 收起时只剩字标，点它展开；展开时字标 + 名称 + 片库名，右边是收起按钮
    if (!expanded) {
      return Center(
        child: _Hoverable(
          onTap: onToggle,
          tooltip: '展开侧栏',
          child: const SizedBox(
            width: 40,
            height: 40,
            child: Center(child: BrandMark()),
          ),
        ),
      );
    }
    return Row(
      children: [
        const SizedBox(width: 6),
        const BrandMark(),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'EmbyJav',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: t.ink,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                libraryName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: t.muted, height: 1.1),
              ),
            ],
          ),
        ),
        _Hoverable(
          onTap: onToggle,
          tooltip: '收起侧栏',
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(
              Icons.keyboard_double_arrow_left_rounded,
              size: 16,
              color: t.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.item, required this.expanded});

  final SideNavItem item;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final color = item.selected ? t.ink : t.ink2;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: _Hoverable(
        onTap: item.onTap,
        selected: item.selected,
        tooltip: expanded ? null : item.label,
        child: SizedBox(
          height: 38,
          child: Row(
            mainAxisAlignment: expanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              if (expanded) const SizedBox(width: 11),
              Badge(
                isLabelVisible: item.badge > 0,
                smallSize: 7,
                backgroundColor: const Color(0xFFFF453A),
                child: Icon(
                  item.icon,
                  size: 18,
                  // 选中项的图标是全界面少数几处用强调色的地方
                  color: item.selected ? t.accent : t.muted,
                ),
              ),
              if (expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: color,
                      letterSpacing: 0.2,
                      fontWeight: item.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 悬停铺淡色、选中铺实一点的底色；几何尺寸在各状态下不变。
class _Hoverable extends StatefulWidget {
  const _Hoverable({
    required this.child,
    required this.onTap,
    this.selected = false,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool selected;
  final String? tooltip;

  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget body = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: widget.selected
                ? t.picked
                : (_hover ? t.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          ),
          child: widget.child,
        ),
      ),
    );
    if (widget.tooltip != null) {
      body = Tooltip(
        message: widget.tooltip!,
        waitDuration: const Duration(milliseconds: 400),
        child: body,
      );
    }
    return body;
  }
}
