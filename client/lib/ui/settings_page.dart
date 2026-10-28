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

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.services,
    required this.onReload,
  });

  final AppServices services;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context) {
    final repo = services.repo;
    return PageScaffold(
      title: '设置',
      body: ListView(
        padding: EdgeInsets.symmetric(horizontal: pagePadding(context) - 12),
        children: [
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('服务器'),
            subtitle: Text(services.client.server),
            // 在家 / 在外面切换地址：不退出登录，令牌留着，换地址时不用重输密码
            trailing: TextButton(
              onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(
                  builder: (_) => LoginPage(
                    store: services.store,
                    notice: '换一个地址：在家用内网地址，在外面用 Tailscale 地址。密码可以不填。',
                  ),
                ),
                (_) => false,
              ),
              child: const Text('更换地址'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.video_library_outlined),
            title: const Text('片库'),
            subtitle: Text(
              '${repo.works.length} 部作品 · 读取于 ${formatDate(repo.loadedAt)} '
              '${repo.loadedAt == null ? '' : '${repo.loadedAt!.hour.toString().padLeft(2, '0')}:${repo.loadedAt!.minute.toString().padLeft(2, '0')}'}',
            ),
            trailing: TextButton(
              onPressed: () async {
                await onReload();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('片库已重新读取')));
                }
              },
              child: const Text('重新读取'),
            ),
          ),
          if (ImportLink.supported)
            ListTile(
              leading: const Icon(Icons.move_to_inbox_outlined),
              title: const Text('导入与刮削'),
              subtitle: const Text('下载文件夹、片库文件夹、代理、字幕、翻译'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ImportSettingsPage(services: services),
                ),
              ),
            ),
          if (ImportLink.supported)
            ListTile(
              leading: const Icon(Icons.health_and_safety_outlined),
              title: const Text('片库体检'),
              subtitle: const Text('找出种子、缩略图缓存、冲突文件等杂项，移到备份；能撤回'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LibraryHealthPage(services: services),
                ),
              ),
            ),
          if (ImportLink.supported)
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('备份'),
              subtitle: const Text('导入、片库体检留下的备份；确认没问题后可以删掉腾空间'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => BackupsPage(services: services),
                ),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.face_outlined),
            title: const Text('演员头像'),
            subtitle: const Text('缺头像的演员用 Gfriends 头像库补上，可以撤回'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    AvatarPage(services: services, onReload: onReload),
              ),
            ),
          ),
          const _ImageCacheTile(),
          ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text('标签整理'),
            subtitle: const Text('统一繁简、同义词，清掉无用标签；核对后启用'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TagReviewPage(services: services),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.contrast),
            title: const Text('外观'),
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
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('退出登录'),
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
    );
  }
}

/// 三选一的分段开关：凹下去的底槽里，选中的那段浮起来（peach 的写法），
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
                    color: mode == value ? t.ground : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: mode == value ? t.line : Colors.transparent,
                    ),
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
class _ImageCacheTile extends StatefulWidget {
  const _ImageCacheTile();

  @override
  State<_ImageCacheTile> createState() => _ImageCacheTileState();
}

class _ImageCacheTileState extends State<_ImageCacheTile> {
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
    return ListTile(
      leading: const Icon(Icons.image_outlined),
      title: const Text('图片缓存'),
      subtitle: Text('$mb MB，不设上限；内网和 Tailscale 地址共用'),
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
