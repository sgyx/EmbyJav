import 'package:flutter/material.dart';

import '../emby/image_cache.dart';
import 'app_shell.dart';
import 'avatar_page.dart';
import 'backups_page.dart';
import 'import_link.dart';
import 'import_settings_page.dart';
import 'library_health_page.dart';
import 'login_page.dart';
import 'tag_review_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// 设置：按用途分组，每组一块抬起的圆角表面，行间细线分隔（不是一长串 ListTile）。
/// 宽屏限宽 720，读起来像一页文档而不是拉满整个窗口的表格。
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.services,
    required this.onReload,
  });

  final AppServices services;
  final Future<void> Function() onReload;

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final repo = services.repo;
    final loaded = repo.loadedAt;
    final pad = pagePadding(context);
    return PageScaffold(
      title: '设置',
      body: ListView(
        padding: EdgeInsets.fromLTRB(pad, 4, pad, 40),
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsGroup(
                    title: '连接',
                    children: [
                      SettingsRow(
                        icon: Icons.dns_outlined,
                        title: '服务器',
                        subtitle: services.client.server,
                        // 在家 / 在外面切换地址：不退出登录，令牌留着，换地址时不用重输密码
                        trailing: TextButton(
                          onPressed:
                              // 压在当前页面上打开：不换了能返回（2026-10-29 Windows 实测原来回不去）；
                              // 登录成功时登录页自己清掉底下的旧界面
                              () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => LoginPage(
                                    store: services.store,
                                    notice: '换一个地址：在家用内网地址，在外面用 Tailscale 地址。密码可以不填。',
                                  ),
                                ),
                              ),
                          child: const Text('更换地址'),
                        ),
                      ),
                    ],
                  ),
                  SettingsGroup(
                    title: '片库',
                    children: [
                      SettingsRow(
                        icon: Icons.video_library_outlined,
                        title: '片库',
                        subtitle:
                            '${repo.works.length} 部作品 · 读取于 ${formatDate(loaded)}'
                            '${loaded == null ? '' : ' ${loaded.hour.toString().padLeft(2, '0')}:${loaded.minute.toString().padLeft(2, '0')}'}',
                        trailing: TextButton(
                          onPressed: () async {
                            await onReload();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('片库已重新读取')),
                              );
                            }
                          },
                          child: const Text('重新读取'),
                        ),
                      ),
                      SettingsRow(
                        icon: Icons.sell_outlined,
                        title: '标签整理',
                        subtitle: '统一繁简、同义词，清掉无用标签；核对后启用',
                        onTap: () =>
                            _push(context, TagReviewPage(services: services)),
                      ),
                      SettingsRow(
                        icon: Icons.face_outlined,
                        title: '演员头像',
                        subtitle: '缺头像的演员用 Gfriends 头像库补上，可以撤回',
                        onTap: () => _push(
                          context,
                          AvatarPage(services: services, onReload: onReload),
                        ),
                      ),
                      const _ImageCacheRow(),
                    ],
                  ),
                  if (ImportLink.supported)
                    SettingsGroup(
                      title: '导入与维护',
                      children: [
                        SettingsRow(
                          icon: Icons.move_to_inbox_outlined,
                          title: '导入与刮削',
                          subtitle: '下载文件夹、片库文件夹、代理、字幕、翻译',
                          onTap: () => _push(
                            context,
                            ImportSettingsPage(services: services),
                          ),
                        ),
                        SettingsRow(
                          icon: Icons.health_and_safety_outlined,
                          title: '片库体检',
                          subtitle: '找出种子、缩略图缓存、冲突文件等杂项，移到备份；能撤回',
                          onTap: () => _push(
                            context,
                            LibraryHealthPage(services: services),
                          ),
                        ),
                        SettingsRow(
                          icon: Icons.inventory_2_outlined,
                          title: '备份',
                          subtitle: '导入、片库体检留下的备份；确认没问题后可以删掉腾空间',
                          onTap: () =>
                              _push(context, BackupsPage(services: services)),
                        ),
                      ],
                    ),
                  SettingsGroup(
                    title: '外观',
                    children: [
                      SettingsRow(
                        icon: Icons.contrast_rounded,
                        title: '深浅色',
                        trailing: ValueListenableBuilder<ThemeMode>(
                          valueListenable: themeModeSetting,
                          builder: (context, mode, _) => _ThemeModePicker(
                            value: mode,
                            onChanged: (m) {
                              themeModeSetting.value = m;
                              services.store.saveThemeMode(m);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  SettingsGroup(
                    children: [
                      SettingsRow(
                        icon: Icons.logout_rounded,
                        title: '退出登录',
                        danger: true,
                        onTap: () async {
                          await services.client.logout();
                          await services.store.clear();
                          if (!context.mounted) return;
                          Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(
                              builder: (_) => LoginPage(store: services.store),
                            ),
                            (_) => false,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置的一组：组名（淡色小字）+ 一块圆角表面，行间细线。
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                title!,
                style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                  color: t.muted,
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusFloating),
              border: Border.all(color: t.lineSoft, width: 0.8),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, c) in children.indexed) ...[
                  // 分隔线从文字处开始，不穿过图标（iOS 设置那样）
                  if (i > 0)
                    Container(
                      height: 0.8,
                      margin: const EdgeInsets.only(left: 62),
                      color: t.lineSoft,
                    ),
                  c,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置的一行：左边图标方块，中间标题和说明，右边按钮或箭头。整行能点时悬停铺淡色。
class SettingsRow extends StatefulWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  @override
  State<SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<SettingsRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final fg = widget.danger ? Theme.of(context).colorScheme.error : t.ink;
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      color: _hover ? t.hover : Colors.transparent,
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: widget.danger ? fg.withValues(alpha: 0.12) : t.sunk,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              widget.icon,
              size: 18,
              color: widget.danger ? fg : t.ink2,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    widget.subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: t.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (widget.trailing != null)
            widget.trailing!
          else if (widget.onTap != null && !widget.danger)
            Icon(Icons.chevron_right_rounded, size: 20, color: t.muted),
        ],
      ),
    );
    if (widget.onTap == null) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: row,
      ),
    );
  }
}

/// 三选一的分段开关：凹下去的底槽里，选中的那段浮起来，
/// 比 Material 的 SegmentedButton 轻，和筛选胶囊放在一起不突兀。
class _ThemeModePicker extends StatelessWidget {
  const _ThemeModePicker({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  static const _options = [
    (ThemeMode.system, '跟随系统'),
    (ThemeMode.light, '浅色'),
    (ThemeMode.dark, '深色'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      height: 32,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.sunk,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.lineSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (mode, label) in _options)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => onChanged(mode),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: mode == value ? t.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: mode == value ? t.line : Colors.transparent,
                    ),
                    boxShadow: [
                      if (mode == value)
                        BoxShadow(
                          color: t.shadow.withValues(alpha: t.shadow.a * 0.5),
                          blurRadius: 6,
                          offset: const Offset(0, 1),
                        ),
                    ],
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: mode == value ? t.ink : t.muted,
                      fontWeight: mode == value
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 图片缓存：显示占用、可清除。清除后图片会重新从 Emby 下载。
class _ImageCacheRow extends StatefulWidget {
  const _ImageCacheRow();

  @override
  State<_ImageCacheRow> createState() => _ImageCacheRowState();
}

class _ImageCacheRowState extends State<_ImageCacheRow> {
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final bytes = await EmbyImageCache.instance.size();
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      // 取不到缓存目录（比如测试环境）时只是不显示大小
    }
  }

  @override
  Widget build(BuildContext context) {
    final mb = _bytes == null
        ? '…'
        : (_bytes! / 1024 / 1024).toStringAsFixed(0);
    return SettingsRow(
      icon: Icons.image_outlined,
      title: '图片缓存',
      subtitle: '$mb MB，不设上限；内网和 Tailscale 地址共用',
      trailing: TextButton(
        onPressed: () async {
          await EmbyImageCache.instance.clear();
          await _measure();
        },
        child: const Text('清除'),
      ),
    );
  }
}
