import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/image_cache.dart';
import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';
import 'theme.dart';

/// 导航切换点：窄于它（手机竖屏）用底部标签，否则用左侧导航栏。
/// 用 Material 的「紧凑」宽度 600，而不是 840：macOS 窗口默认只有 800 宽，用 840 会让电脑也显示成手机布局。
const navBreakpoint = 600.0;

/// 页面左右留白：桌面宽一些，手机窄一些。
double pagePadding(BuildContext context) =>
    MediaQuery.sizeOf(context).width < navBreakpoint ? 14 : 24;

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

/// 页面骨架：顶部一条胶囊搜索框和图标按钮，下面是大标题，再下面是内容。
/// 不用 AppBar：标题跟内容一起排版，看起来不像模板程序。
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.onSearch,
    this.actions = const [],
    this.titleTrailing,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final VoidCallback? onSearch;
  final List<Widget> actions;
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 12, pad - 6, 0),
              child: Row(
                children: [
                  // 手机上厂牌、系列是从片库推进来的，左上角要能返回
                  if (ModalRoute.of(context)?.canPop ?? false) ...[
                    RoundIconButton(
                      icon: Icons.arrow_back,
                      tooltip: '返回',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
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
              padding: EdgeInsets.fromLTRB(pad, 18, pad, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Row(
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
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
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
                  ),
                  ?titleTrailing,
                ],
              ),
            ),
            Expanded(child: body),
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
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: t.line),
              color: t.surface,
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 18, color: t.muted),
                const SizedBox(width: 8),
                Text(
                  '搜索番号、演员、标题',
                  style: TextStyle(fontSize: 14, color: t.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形图标按钮：返回、字幕等。带一圈细线，在封面或黑色播放画面上也看得清。
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final button = HoverSurface(
      onTap: onTap,
      radius: 999,
      padding: EdgeInsets.zero,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: t.line),
        ),
        child: Icon(icon, size: 18, color: t.ink2),
      ),
    );
    return tooltip == null
        ? button
        : Tooltip(
            message: tooltip!,
            waitDuration: const Duration(milliseconds: 400),
            child: button,
          );
  }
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
            RoundIconButton(
              icon: Icons.arrow_back,
              tooltip: '返回',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child:
                  child ??
                  Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
            ),
            for (final a in actions) ...[const SizedBox(width: 6), a],
          ],
        ),
      ),
    );
  }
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
            Icon(icon, size: 32, color: t.muted),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: t.muted),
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

/// 胶囊：筛选开关、下拉、标签共用。选中时实心反色。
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
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? t.ink : t.surface,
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
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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
class WorkBadges extends StatelessWidget {
  const WorkBadges(this.work, {super.key});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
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
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: t.badgeFill,
              borderRadius: BorderRadius.circular(AppTokens.radiusBadge),
            ),
            child: Text(
              l,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: t.ink,
                height: 1.1,
              ),
            ),
          ),
      ],
    );
  }
}

/// 封面加圆角，叠上角标、看过标记、进度条。
class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.decodeWidth,
    required this.work,
    this.progress,
  });

  final String url;
  final int decodeWidth;
  final Work work;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
      child: Stack(
        fit: StackFit.expand,
        children: [
          NetImage(url, decodeWidth: decodeWidth),
          Positioned(top: 6, left: 6, right: 6, child: WorkBadges(work)),
          if (work.watched)
            const Positioned(
              right: 6,
              bottom: 8,
              child: Icon(Icons.check_circle, size: 16, color: Colors.white70),
            ),
          if (progress != null && progress! > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: progress!.clamp(0, 1).toDouble(),
                minHeight: 3,
              ),
            ),
        ],
      ),
    );
  }
}

/// 卡片下方两行：番号加粗；第二行灰色的年份和演员（或调用方给的说明）。
class _CardCaption extends StatelessWidget {
  const _CardCaption({required this.work, this.subtitle});

  final Work work;
  final String? subtitle;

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
        const SizedBox(height: 8),
        Text(
          work.code,
          maxLines: 1,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: t.ink,
            letterSpacing: 0.2,
          ),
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
    return HoverSurface(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Cover(
              url: client.imageUrl(work.item, maxWidth: posterFetchWidth),
              decodeWidth: 360,
              work: work,
              progress: work.inProgress ? work.progress : null,
            ),
          ),
          _CardCaption(work: work),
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
    return HoverSurface(
      onTap: onTap,
      child: Column(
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
            ),
          ),
          _CardCaption(work: work, subtitle: subtitle),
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
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 6, bottom: 4),
            child: Row(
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
                  TextButton(onPressed: onMore, child: Text(trailing ?? '查看全部'))
                else if (trailing != null)
                  Text(
                    trailing!,
                    style: TextStyle(
                      fontSize: 12,
                      color: t.muted,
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
      margin: margin ?? EdgeInsets.fromLTRB(pad, 0, pad, 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (filters.isNotEmpty) ...[
            Wrap(spacing: 6, runSpacing: 6, children: filters),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              Text(
                count,
                style: TextStyle(
                  fontSize: 12,
                  color: t.muted,
                  fontFeatures: tabular,
                ),
              ),
              const Spacer(),
              if (sort != null)
                Flexible(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: sort,
                  ),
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
  Widget build(BuildContext context) =>
      Container(width: 1, height: 30, color: AppTokens.of(context).line);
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
    return HoverSurface(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radiusSurface),
              child: ColoredBox(
                color: t.sunk,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 2),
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
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: t.ink,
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
      borderSide: BorderSide(color: t.line),
    );
    return SizedBox(
      width: 200,
      height: 30,
      child: TextField(
        onChanged: onChanged,
        style: TextStyle(fontSize: 12.5, color: t.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12.5, color: t.muted),
          prefixIcon: Icon(Icons.search, size: 15, color: t.muted),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          contentPadding: EdgeInsets.zero,
          fillColor: t.ground,
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill.copyWith(borderSide: BorderSide(color: t.ink2)),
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
