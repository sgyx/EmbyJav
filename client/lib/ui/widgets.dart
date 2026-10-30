import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/image_cache.dart';
import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import '../platform.dart';
import 'theme.dart';

/// 导航切换点：窄于它（手机竖屏）用底部标签，否则用左侧导航栏。
/// 用 Material 的「紧凑」宽度 600，而不是 840：macOS 窗口默认只有 800 宽，用 840 会让电脑也显示成手机布局。
const navBreakpoint = 600.0;

/// 用宽屏布局（左侧导航栏）还是手机布局（底部标签）。
/// Quest 上固定用宽屏：平面窗口的逻辑宽度可能不到 [navBreakpoint]，按宽度判断会显示成手机样式（2026-10-29 Quest 3 实测），
/// 而头显里用手柄点选，底部标签既不好点也不像电视/电脑。不能为此改 [navBreakpoint]：那样手机横屏也会变。
bool useWideLayout(BuildContext context) =>
    AppPlatform.isQuest || MediaQuery.sizeOf(context).width >= navBreakpoint;

/// 页面左右留白：桌面宽一些，手机窄一些。
double pagePadding(BuildContext context) => useWideLayout(context) ? 24 : 14;

/// 读数类文字（数量、时长、日期）用等宽数字，数字变化时不跳动。
const tabular = [FontFeature.tabularFigures()];

/// 竖版海报一律按这个宽度向 Emby 要。宽度是图片缓存键的一部分（emby/image_cache.dart），
/// 片库卡片和厂牌、系列列表的小封面用同一个宽度，同一张海报只下载、只存一份。显示得小的地方用 decodeWidth 缩小解码。
const posterFetchWidth = 360;

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String formatLength(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} 分钟';
  final m = d.inMinutes % 60;
  return m == 0 ? '${d.inHours} 小时' : '${d.inHours} 小时 $m 分';
}

String formatDate(DateTime? d) => d == null
    ? '-'
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 网络图片：加载中和失败都显示低一档的底色块；按显示宽度解码，省内存；落盘缓存。
class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.decodeWidth,
  });

  final String url;
  final BoxFit fit;
  final int? decodeWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(color: AppTokens.of(context).sunk);
    return Image(
      // 磁盘缓存，键不含服务器地址：内网和 Tailscale 两个地址共用一份（emby/image_cache.dart）
      image: ResizeImage.resizeIfNeeded(
        decodeWidth,
        null,
        EmbyImageProvider.of(url),
      ),
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
      frameBuilder: (_, child, frame, wasSync) =>
          wasSync || frame != null ? child : placeholder,
    );
  }
}

/// 一级页面大标题上方的英文小标。页面不传 eyebrow 时按标题查这张表（片库、厂牌、系列页的标题是参数传进来的）。
const pageEyebrows = {
  '首页': 'Home',
  '片库': 'Library',
  '演员': 'Actresses',
  '厂牌': 'Studios',
  '系列': 'Series',
  'VR': 'Virtual Reality',
  '想要': 'Wishlist',
  '导入': 'Import',
  '设置': 'Settings',
};

/// 页面骨架：顶部一条胶囊搜索框和图标按钮，下面是大标题，再下面是内容。
/// 不用 AppBar：标题跟内容一起排版，看起来不像模板程序。
///
/// 给 [slivers] 而不是 [body] 时，顶部跟着内容一起滚：往下滑整个顶部收起，
/// 往上滑一点 [floating]（筛选区）就浮出来，不用滚回最上面（片库，手机上屏幕矮，筛选区占了快一半）。
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.body,
    this.slivers,
    this.floating,
    this.eyebrow,
    this.subtitle,
    this.onSearch,
    this.actions = const [],
    this.titleTrailing,
  }) : assert((body == null) != (slivers == null));

  final String title;

  /// 大标题上方的英文小标（HOME、LIBRARY）。杂志式排版：小而疏的英文配大而密的中文。
  final String? eyebrow;
  final String? subtitle;
  final Widget? body;
  final List<Widget>? slivers;
  final Widget? floating;
  final VoidCallback? onSearch;
  final List<Widget> actions;
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final eyebrow = this.eyebrow ?? pageEyebrows[title];
    final header = <Widget>[
      Padding(
        padding: EdgeInsets.fromLTRB(pad, 12, pad - 6, 0),
        child: Row(
          children: [
            // 手机上厂牌、系列是从片库推进来的，左上角要能返回
            if (ModalRoute.of(context)?.canPop ?? false) ...[
              const BackGlassButton(),
              const SizedBox(width: 10),
            ],
            if (onSearch != null)
              Expanded(child: SearchPill(onTap: onSearch!))
            else
              const Spacer(),
            const SizedBox(width: 8),
            ...actions,
          ],
        ),
      ),
      Padding(
        // 滚动模式下筛选区自带 8 的上边距（浮在顶上时不贴边），这里少留 8
        padding: EdgeInsets.fromLTRB(
          pad,
          22,
          pad,
          this.slivers == null ? 16 : 8,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (eyebrow != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, left: 1),
                      child: Text(
                        eyebrow.toUpperCase(),
                        maxLines: 1,
                        style: eyebrowStyle(t),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(width: 12),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            subtitle!,
                            style: TextStyle(
                              fontSize: 13,
                              color: t.muted,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            ?titleTrailing,
          ],
        ),
      ),
    ];
    final slivers = this.slivers;
    final floating = this.floating;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: slivers == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...header,
                  Expanded(child: body!),
                ],
              )
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: header,
                    ),
                  ),
                  if (floating != null)
                    // 浮在网格上面时要有底色，不然边上透出底下的封面
                    SliverFloatingHeader(
                      child: ColoredBox(
                        color: t.ground,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: floating,
                        ),
                      ),
                    ),
                  ...slivers,
                ],
              ),
      ),
    );
  }
}

/// 胶囊搜索框（点一下进搜索页）。
class SearchPill extends StatelessWidget {
  const SearchPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: HoverSurface(
          onTap: onTap,
          radius: 999,
          padding: EdgeInsets.zero,
          // 不描边，只是比底色高一档的一块：放在大标题上方不抢眼
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: t.sunk.withValues(alpha: 0.7),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 18, color: t.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '搜索番号、演员、标题',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: t.muted,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形毛玻璃图标按钮：返回、字幕等。压在封面、氛围光或黑色播放画面上都看得清。
class RoundIconButton extends StatefulWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.iconSize = 18,
    this.iconOffset = Offset.zero,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double iconSize;

  /// 视觉居中的微调：左箭头这类形状几何居中时看起来偏右。
  final Offset iconOffset;

  @override
  State<RoundIconButton> createState() => _RoundIconButtonState();
}

class _RoundIconButtonState extends State<RoundIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Glass(
            shape: BoxShape.circle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              color: _hover ? t.hover : Colors.transparent,
              alignment: Alignment.center,
              child: Transform.translate(
                offset: widget.iconOffset,
                child: Icon(
                  widget.icon,
                  size: widget.iconSize,
                  color: _hover ? t.ink : t.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? button
        : Tooltip(
            message: widget.tooltip!,
            waitDuration: const Duration(milliseconds: 400),
            child: button,
          );
  }
}

/// 返回按钮：毛玻璃圆钮里一个细的左尖角（不用 Material 的箭头，那个太像模板程序）。
class BackGlassButton extends StatelessWidget {
  const BackGlassButton({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RoundIconButton(
    icon: Icons.arrow_back_ios_new_rounded,
    iconSize: 15,
    iconOffset: const Offset(-1, 0),
    tooltip: '返回',
    onTap: onTap ?? () => Navigator.of(context).maybePop(),
  );
}

/// 推进来的二级页面（详情、搜索）顶部：返回按钮 + 标题或任意内容 + 右侧按钮。
/// 代替 AppBar，和一级页面的 [PageScaffold] 顶部对齐。
class SubpageBar extends StatelessWidget {
  const SubpageBar({
    super.key,
    this.title,
    this.child,
    this.actions = const [],
  });

  final String? title;

  /// 放在标题位置的内容（比如搜索框），给了就不显示 [title]。
  final Widget? child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final pad = pagePadding(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(pad - 4, 10, pad - 4, 0),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            const BackGlassButton(),
            const SizedBox(width: 12),
            Expanded(
              child:
                  child ??
                  Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                    ),
                  ),
            ),
            for (final a in actions) ...[const SizedBox(width: 6), a],
          ],
        ),
      ),
    );
  }
}

/// 字标：和应用图标一样的墨黑圆角方块 + 金色胶片 C（packaging/icons/src/embyjav-small.svg）。
/// 侧栏、登录页、启动页共用。直接画路径而不放图片：不加依赖，任何大小都清晰。
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _BrandMarkPainter()),
  );
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(s * 0.24),
    );
    canvas.drawRRect(box, Paint()..color = const Color(0xFF090909));
    // 简化版图标的路径，原图画布 256；主体略偏下，挪回正中
    canvas.save();
    canvas.scale(s / 256);
    canvas.translate(128 - 134, 128 - 151);
    final c = Path()
      ..moveTo(42, 149)
      ..cubicTo(53, 88, 109, 55, 166, 65)
      ..cubicTo(201, 71, 227, 95, 234, 126)
      ..lineTo(207, 137)
      ..cubicTo(198, 111, 176, 97, 151, 94)
      ..cubicTo(112, 90, 81, 114, 74, 150)
      ..cubicTo(67, 184, 87, 206, 122, 208)
      ..cubicTo(156, 210, 184, 190, 192, 161)
      ..lineTo(220, 171)
      ..cubicTo(207, 228, 159, 254, 111, 246)
      ..cubicTo(56, 237, 34, 195, 42, 149)
      ..close();
    canvas.drawPath(
      c,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF7E6B1), Color(0xFFB8843D), Color(0xFFFFF0C3)],
        ).createShader(const Rect.fromLTWH(34, 55, 200, 193)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) => false;
}

/// 空状态：一个淡色图标加一行说明，居中。
class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.sunk,
                border: Border.all(color: t.lineSoft),
              ),
              child: Icon(icon, size: 24, color: t.muted),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.6, color: t.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 可点的区域：悬停时在内容外圈铺一层淡色，几何尺寸不变。没有水波纹。
class HoverSurface extends StatefulWidget {
  const HoverSurface({
    super.key,
    required this.child,
    required this.onTap,
    this.radius = AppTokens.radiusFloating,
    this.padding = const EdgeInsets.all(6),
  });

  final Widget child;
  final VoidCallback onTap;
  final double radius;
  final EdgeInsets padding;

  @override
  State<HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<HoverSurface> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: widget.padding,
          decoration: BoxDecoration(
            color: _hover ? t.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 作品卡片的悬停：不铺底色，而是封面微微浮起（放大一点、加投影），番号变成强调色。
/// 像画廊里走近一幅画：卡片的位置和外圈尺寸不变，只有封面在动。
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.onTap, required this.builder});

  final VoidCallback onTap;
  final Widget Function(BuildContext context, bool hover) builder;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        // 手机、Quest 没有悬停：按下时整张卡片轻轻缩一下，松手回弹，代替水波纹
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          // 和 HoverSurface 一样留 6px：网格、CardRow 都按这个外圈对齐
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: widget.builder(context, _hover),
          ),
        ),
      ),
    );
  }
}

/// 胶囊：筛选开关、下拉、标签共用。没选中是细线空心，选中是实心反色。
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.count,
    this.trailingIcon,
    this.onClear,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final int? count;
  final IconData? trailingIcon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final fg = selected ? t.ground : t.ink2;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: selected ? t.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? t.ink : t.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 选中的演员名、标签可能很长；限宽省略。不用 Flexible：胶囊也可能放在横向滚动里，宽度不受限
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: fg,
                    letterSpacing: 0.2,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    color: selected ? t.ground : t.muted,
                    fontFeatures: tabular,
                  ),
                ),
              ],
              if (onClear != null) ...[
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: onClear,
                  child: Icon(Icons.close, size: 14, color: fg),
                ),
              ] else if (trailingIcon != null) ...[
                const SizedBox(width: 2),
                Icon(
                  trailingIcon,
                  size: 16,
                  color: selected ? t.ground : t.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 作品卡片上的小角标：中文字幕、4K、VR、多段、版本数。
/// 封面颜色千变万化，角标一律用半透明黑底白字，深浅主题下都一样（像影院海报上的贴标）。
class WorkBadges extends StatelessWidget {
  const WorkBadges(this.work, {super.key});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final labels = [
      if (work.isVr) 'VR',
      if (work.hasChineseSub) '字幕',
      if (work.is4K) '4K',
      if (work.isMultiPart && !work.isVr) '多段',
      if (work.versions.length > 1) '${work.versions.length} 版',
    ];
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final l in labels)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: const Color(0x99000000),
              borderRadius: BorderRadius.circular(AppTokens.radiusBadge),
              border: Border.all(color: const Color(0x26FFFFFF), width: 0.6),
            ),
            child: Text(
              l,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: Color(0xFFF4F0E8),
                height: 1.1,
              ),
            ),
          ),
      ],
    );
  }
}

/// 封面：圆角、细线描边，叠上角标、看过标记、进度条。悬停时浮起（放大一点、加投影）。
class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.decodeWidth,
    required this.work,
    this.progress,
    this.hover = false,
  });

  final String url;
  final int decodeWidth;
  final Work work;
  final double? progress;
  final bool hover;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    const radius = BorderRadius.all(Radius.circular(AppTokens.radiusSurface));
    return AnimatedScale(
      scale: hover ? 1.025 : 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: hover ? t.shadow : Colors.transparent,
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          // 细线描边：浅色主题里浅色封面不至于和纸白底化在一起
          border: Border.all(color: t.lineSoft, width: 0.8),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NetImage(url, decodeWidth: decodeWidth),
              Positioned(top: 7, left: 7, right: 7, child: WorkBadges(work)),
              if (work.watched)
                Positioned(
                  right: 7,
                  bottom: 9,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: const BoxDecoration(
                      color: Color(0x99000000),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Color(0xFFF4F0E8),
                    ),
                  ),
                ),
              if (progress != null && progress! > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    height: 3,
                    color: const Color(0x66000000),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress!.clamp(0, 1).toDouble(),
                      child: ColoredBox(color: t.accent),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 卡片下方两行：番号加粗（悬停时变强调色）；第二行淡色的年份和演员（或调用方给的说明）。
class _CardCaption extends StatelessWidget {
  const _CardCaption({required this.work, this.subtitle, this.hover = false});

  final Work work;
  final String? subtitle;
  final bool hover;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final second =
        subtitle ??
        [
          if (work.year != null) '${work.year}',
          if (work.actors.isNotEmpty) work.actors.join('、'),
        ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 9),
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 160),
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: hover ? t.accent : t.ink,
            letterSpacing: 0.3,
          ),
          child: Text(work.code, maxLines: 1),
        ),
        const SizedBox(height: 2),
        Text(
          second,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: t.muted, fontFeatures: tabular),
        ),
      ],
    );
  }
}

/// 竖版海报卡片：片库、演员页等网格用。
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.work,
    required this.client,
    required this.onTap,
  });

  final Work work;
  final EmbyClient client;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverLift(
      onTap: onTap,
      builder: (context, hover) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Cover(
              url: client.imageUrl(work.item, maxWidth: posterFetchWidth),
              decodeWidth: 360,
              work: work,
              progress: work.inProgress ? work.progress : null,
              hover: hover,
            ),
          ),
          _CardCaption(work: work, hover: hover),
        ],
      ),
    );
  }
}

/// 横版封面卡片：继续观看、VR 用。高度由外面给（CardRow 的行高、网格的比例）。
class WideCard extends StatelessWidget {
  const WideCard({
    super.key,
    required this.work,
    required this.client,
    required this.subtitle,
    required this.onTap,
    this.progress,
  });

  final Work work;
  final EmbyClient client;
  final String subtitle;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverLift(
      onTap: onTap,
      builder: (context, hover) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 封面占掉标题以外的全部高度，不用固定比例：字体放大或格子变矮时只是封面裁多一点，
          // 不会把标题挤出格子（Quest 上字放大 1.15 倍时出现过 BOTTOM OVERFLOWED）
          Expanded(
            child: _Cover(
              url: client.backdropUrl(work.item, maxWidth: 640),
              decodeWidth: 640,
              work: work,
              progress: progress,
              hover: hover,
            ),
          ),
          _CardCaption(work: work, subtitle: subtitle, hover: hover),
        ],
      ),
    );
  }
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.person,
    required this.client,
    this.radius = 22,
  });

  final EmbyPerson person;
  final EmbyClient client;
  final double radius;

  /// 头像一律按这个宽度向 Emby 要图。宽度是缓存键的一部分，以前按显示大小要（演员页还是按窗口宽度算的），
  /// 换个窗口大小、换个页面就是另一个键，同一位演员反复下载（2026-10-28 发现）。头像本来就小，统一一个宽度，一位演员只存一份。
  static const fetchWidth = 240;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final url = client.personImageUrl(person, maxWidth: fetchWidth);
    return CircleAvatar(
      radius: radius,
      backgroundColor: t.sunk,
      foregroundImage: url == null ? null : EmbyImageProvider.of(url),
      child: Text(
        person.name.isEmpty ? '?' : person.name.characters.first,
        style: TextStyle(fontSize: radius * 0.7, color: t.ink2),
      ),
    );
  }
}

/// 作品网格的列宽和比例；[WorkGrid] 和 [WorkSliverGrid] 共用，两处看起来一样。
const workGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 190,
  childAspectRatio: 0.56,
  crossAxisSpacing: 4,
  mainAxisSpacing: 6,
);

/// 放在 CustomScrollView 里的作品网格：上面有页头（演员、厂牌、系列页）时用，页头跟着一起滚。
class WorkSliverGrid extends StatelessWidget {
  const WorkSliverGrid({
    super.key,
    required this.works,
    required this.client,
    required this.onOpen,
  });

  final List<Work> works;
  final EmbyClient client;
  final void Function(Work) onOpen;

  @override
  Widget build(BuildContext context) {
    final pad = pagePadding(context) - 6;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(pad, 4, pad, 24),
      sliver: SliverGrid.builder(
        gridDelegate: workGridDelegate,
        itemCount: works.length,
        itemBuilder: (_, i) => PosterCard(
          work: works[i],
          client: client,
          onTap: () => onOpen(works[i]),
        ),
      ),
    );
  }
}

/// 自适应列数的作品网格。
class WorkGrid extends StatelessWidget {
  const WorkGrid({
    super.key,
    required this.works,
    required this.client,
    required this.onOpen,
    this.shrinkWrap = false,
    this.padding,
  });

  final List<Work> works;
  final EmbyClient client;
  final void Function(Work) onOpen;
  final bool shrinkWrap;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    // 卡片自带 6px 悬停外圈，网格左右少留 6px，让封面和标题对齐
    final pad = pagePadding(context) - 6;
    return GridView.builder(
      padding: padding ?? EdgeInsets.fromLTRB(pad, 4, pad, 24),
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      gridDelegate: workGridDelegate,
      itemCount: works.length,
      itemBuilder: (_, i) => PosterCard(
        work: works[i],
        client: client,
        onTap: () => onOpen(works[i]),
      ),
    );
  }
}

/// 首页等处的一段：标题 + 右侧说明或「查看全部」+ 内容。用留白分段，不套卡片框。
class Section extends StatelessWidget {
  const Section({
    super.key,
    required this.title,
    this.trailing,
    this.onMore,
    required this.child,
  });

  final String title;
  final String? trailing;
  final VoidCallback? onMore;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 6, bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 标题可能很长（「同系列：彼女のお姉さんは…」），占剩下的宽度、放不下就省略
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: 8),
                if (onMore != null)
                  _MoreLink(label: trailing ?? '查看全部', onTap: onMore!)
                else if (trailing != null)
                  Text(
                    trailing!,
                    style: TextStyle(
                      fontSize: 12,
                      color: t.muted,
                      letterSpacing: 0.2,
                      fontFeatures: tabular,
                    ),
                  ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// 「查看全部 →」：淡色文字，悬停时变正文色、箭头右移一点。
class _MoreLink extends StatefulWidget {
  const _MoreLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_MoreLink> createState() => _MoreLinkState();
}

class _MoreLinkState extends State<_MoreLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final color = _hover ? t.ink : t.muted;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
              ),
              AnimatedPadding(
                duration: const Duration(milliseconds: 160),
                padding: EdgeInsets.only(left: _hover ? 6 : 3),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 横向滚动的一行卡片。
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    required this.height,
    required this.itemWidth,
    required this.children,
  });

  final double height;
  final double itemWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (_, i) => SizedBox(width: itemWidth, child: children[i]),
      ),
    );
  }
}

/// 筛选区：一个圆角底色块，上排是开关和下拉，下排是数量和排序。用一层底色区分，不再套框。
class FilterPanel extends StatelessWidget {
  const FilterPanel({
    super.key,
    required this.filters,
    required this.count,
    this.sort,
    this.margin,
  });

  final List<Widget> filters;
  final String count;
  final Widget? sort;
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    return Container(
      margin: margin ?? EdgeInsets.fromLTRB(pad, 0, pad, 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.lineSoft, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (filters.isNotEmpty) ...[
            Wrap(spacing: 6, runSpacing: 6, children: filters),
            const SizedBox(height: 4),
          ],
          // 放得下时数量在左、排序在右；手机上放不下，排序整排换到下一行，不再横向滚动藏掉一截
          // （以前是一行里从右往左滚，手机上最左边的「入库时间」一进来就被挡住）。
          // 字放得很大时一行也放不下，才在行内横向滚动，从左边开始
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  count,
                  style: TextStyle(
                    fontSize: 12,
                    color: t.muted,
                    letterSpacing: 0.2,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              if (sort != null)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: sort,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 筛选区里的竖线分隔。
class FilterDivider extends StatelessWidget {
  const FilterDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(vertical: 6),
    color: AppTokens.of(context).line,
  );
}

/// 一排文字排序按钮；当前项加粗并带箭头，再点一次反向。
class SortButtons<T> extends StatelessWidget {
  const SortButtons({
    super.key,
    required this.values,
    required this.label,
    required this.current,
    required this.descending,
    required this.onTap,
  });

  final List<T> values;
  final String Function(T) label;
  final T current;
  final bool descending;
  final ValueChanged<T> onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final v in values)
          TextButton(
            onPressed: () => onTap(v),
            style: TextButton.styleFrom(
              foregroundColor: v == current ? t.ink : t.muted,
              textStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: v == current ? FontWeight.w600 : FontWeight.w400,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
            ),
            child: Text(
              '${label(v)}${v == current ? (descending ? ' ↓' : ' ↑') : ''}',
            ),
          ),
      ],
    );
  }
}

/// 厂牌、系列的卡片：并排三张最新作品的海报，下面是名称和作品数。
class GroupTile extends StatelessWidget {
  const GroupTile({
    super.key,
    required this.name,
    required this.works,
    required this.client,
    required this.onTap,
    this.subtitle,
  });

  final String name;
  final List<Work> works;
  final EmbyClient client;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final covers = works.take(3).toList();
    return HoverLift(
      onTap: onTap,
      builder: (context, hover) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
                boxShadow: [
                  BoxShadow(
                    color: hover ? t.shadow : Colors.transparent,
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
                child: ColoredBox(
                  color: t.sunk,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 1.5),
                        Expanded(
                          child: i < covers.length
                              ? NetImage(
                                  client.imageUrl(
                                    covers[i].item,
                                    maxWidth: posterFetchWidth,
                                  ),
                                  // 格子小，按 240 解码省内存；磁盘上和片库卡片共用 360 那张
                                  decodeWidth: 240,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: hover ? t.accent : t.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle ?? '${works.length} 部',
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              color: t.muted,
              fontFeatures: tabular,
            ),
          ),
        ],
      ),
    );
  }
}

/// 页面内的小搜索框：演员、厂牌、系列列表里按名字过滤。
class InlineSearchField extends StatelessWidget {
  const InlineSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
  });

  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide(color: t.lineSoft),
    );
    return SizedBox(
      width: 200,
      height: 32,
      child: TextField(
        onChanged: onChanged,
        style: TextStyle(fontSize: 12.5, color: t.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12.5, color: t.muted),
          prefixIcon: Icon(Icons.search_rounded, size: 15, color: t.muted),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          contentPadding: EdgeInsets.zero,
          // 放在筛选区（抬起的表面）里，用底色显得凹下去
          fillColor: t.ground,
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill.copyWith(borderSide: BorderSide(color: t.accent)),
        ),
      ),
    );
  }
}

String resumeSubtitle(ResumeEntry e) {
  if (e.work.isMultiPart && e.item.indexNumber != null) {
    final total = e.work.item.childCount;
    return '第 ${e.item.indexNumber} 段${total == null ? '' : ' / 共 $total 段'}';
  }
  return '剩 ${formatLength(e.remaining)}';
}
