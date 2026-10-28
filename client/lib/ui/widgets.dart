import 'package:flutter/material.dart';

import '../emby/emby_client.dart';
import '../emby/models.dart';
import '../library/library_repository.dart';
import '../library/work.dart';

/// 导航切换点：窄于它（手机竖屏）用底部标签，否则用左侧导航栏。
/// 用 Material 的「紧凑」宽度 600，而不是 840：macOS 窗口默认只有 800 宽，用 840 会让电脑也显示成手机布局。
const navBreakpoint = 600.0;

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

/// 网络图片：失败时显示占位色块；按显示宽度解码，省内存。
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
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    );
    return Image.network(
      url,
      fit: fit,
      cacheWidth: decodeWidth,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : placeholder,
    );
  }
}

/// 作品卡片上的小角标：中文字幕、4K、VR、多段、看过。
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
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final l in labels)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              l,
              style: TextStyle(fontSize: 10, color: scheme.onPrimaryContainer),
            ),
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
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(
                    client.imageUrl(work.item, maxWidth: 360),
                    decodeWidth: 360,
                  ),
                  Positioned(
                    top: 4,
                    left: 4,
                    right: 4,
                    child: WorkBadges(work),
                  ),
                  if (work.watched)
                    const Positioned(
                      right: 4,
                      bottom: 6,
                      child: Icon(
                        Icons.check_circle,
                        size: 18,
                        color: Colors.white70,
                      ),
                    ),
                  if (work.inProgress && work.progress > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: work.progress.clamp(0, 1).toDouble(),
                        minHeight: 3,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(work.code, style: theme.textTheme.labelLarge, maxLines: 1),
          Text(
            work.actors.isEmpty ? (work.title ?? '') : work.actors.join('、'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 横版封面卡片：继续观看、VR 用。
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
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.5,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(
                    client.backdropUrl(work.item, maxWidth: 640),
                    decodeWidth: 640,
                  ),
                  Positioned(
                    top: 4,
                    left: 4,
                    right: 4,
                    child: WorkBadges(work),
                  ),
                  if (progress != null)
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
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: work.code, style: theme.textTheme.labelLarge),
                TextSpan(
                  text: '  $subtitle',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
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

  @override
  Widget build(BuildContext context) {
    final url = client.personImageUrl(person, maxWidth: (radius * 4).round());
    return CircleAvatar(
      radius: radius,
      foregroundImage: url == null ? null : NetworkImage(url),
      child: Text(person.name.isEmpty ? '?' : person.name.characters.first),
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
    this.padding = const EdgeInsets.all(12),
  });

  final List<Work> works;
  final EmbyClient client;
  final void Function(Work) onOpen;
  final bool shrinkWrap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: padding,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        childAspectRatio: 0.58,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
      ),
      itemCount: works.length,
      itemBuilder: (_, i) => PosterCard(
        work: works[i],
        client: client,
        onTap: () => onOpen(works[i]),
      ),
    );
  }
}

/// 首页等处的一行：标题 + 右侧说明 + 内容。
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
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const Spacer(),
              if (onMore != null)
                TextButton(onPressed: onMore, child: Text(trailing ?? '查看全部'))
              else if (trailing != null)
                Text(
                  trailing!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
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
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) => SizedBox(width: itemWidth, child: children[i]),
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
