import 'package:flutter/material.dart';

import '../library/tag_map.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 标签整理：把映射表套在当前片库上，列出「合并了什么、丢掉了什么」，用户核对后打开开关。
/// 映射表本身在 library/tag_map.dart，有出入改那里。
class TagReviewPage extends StatefulWidget {
  const TagReviewPage({super.key, required this.services});

  final AppServices services;

  @override
  State<TagReviewPage> createState() => _TagReviewPageState();
}

class _Merged {
  _Merged(this.tag);

  final String tag;
  int works = 0;

  /// 原始写法 → 出现在几部作品里。
  final sources = <String, int>{};
}

class _TagReviewPageState extends State<TagReviewPage> {
  late bool _on = widget.services.repo.useUnifiedTags;

  Future<void> _set(bool on) async {
    setState(() => _on = on);
    widget.services.repo.useUnifiedTags = on;
    await widget.services.store.saveUnifiedTags(on);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final works = widget.services.repo.works;

    // 原始标签出现在几部作品里
    final rawCounts = <String, int>{};
    for (final w in works) {
      for (final tag in w.tags.toSet()) {
        rawCounts[tag] = (rawCounts[tag] ?? 0) + 1;
      }
    }
    final merged = <String, _Merged>{};
    final dropped = <String, (String, int)>{};
    for (final e in rawCounts.entries) {
      for (final part in splitJoinedTag(e.key)) {
        final unified = unifyTag(part);
        if (unified == null) {
          final (reason, n) = dropped[part] ?? (dropReason(part) ?? '', 0);
          dropped[part] = (reason, n + e.value);
          continue;
        }
        final m = merged.putIfAbsent(unified, () => _Merged(unified));
        m.sources[e.key] = (m.sources[e.key] ?? 0) + e.value;
      }
    }
    for (final w in works) {
      for (final tag in unifyTags(w.tags)) {
        merged[tag]?.works++;
      }
    }
    final changed =
        merged.values
            .where((m) => m.sources.length > 1 || m.sources.keys.first != m.tag)
            .toList()
          ..sort((a, b) => b.works.compareTo(a.works));
    final unchanged = merged.values.where((m) => !changed.contains(m)).toList()
      ..sort((a, b) => b.works.compareTo(a.works));
    final droppedList = dropped.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));

    Widget heading(String text, String note) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(text, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              note,
              style: TextStyle(
                fontSize: 12,
                color: t.muted,
                fontFeatures: tabular,
              ),
            ),
          ),
        ],
      ),
    );
    Widget chip(String text, {int? count, bool strike = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: t.sunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: text,
              style: TextStyle(
                color: strike ? t.muted : t.ink2,
                decoration: strike ? TextDecoration.lineThrough : null,
                decorationColor: t.muted,
              ),
            ),
            if (count != null)
              TextSpan(
                text: '  $count',
                style: TextStyle(color: t.muted, fontFeatures: tabular),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 12),
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SubpageBar(title: '标签整理'),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(pad, 16, pad, 32),
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(
                        AppTokens.radiusFloating,
                      ),
                      border: Border.all(color: t.lineSoft),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '使用整理后的标签',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '原始 ${rawCounts.length} 个 → 整理后 ${merged.length} 个，'
                                '丢弃 ${dropped.length} 个。只影响 App 里的显示和筛选，不改 Emby。',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: t.muted,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Switch(value: _on, onChanged: _set),
                      ],
                    ),
                  ),
                  heading('合并', '${changed.length} 个统一标签，右边是 Emby 里的原始写法和作品数'),
                  for (final m in changed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 140,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: m.tag,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: t.ink,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '  ${m.works}',
                                    style: TextStyle(
                                      color: t.muted,
                                      fontFeatures: tabular,
                                    ),
                                  ),
                                ],
                              ),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final e in m.sources.entries)
                                  chip(e.key, count: e.value),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  heading('丢弃', '${dropped.length} 个，不显示、不能筛选'),
                  for (final e in droppedList)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Flexible(
                            child: chip(e.key, count: e.value.$2, strike: true),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              e.value.$1,
                              style: TextStyle(fontSize: 12, color: t.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  heading('保持不变', '${unchanged.length} 个'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in unchanged) chip(m.tag, count: m.works),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
