import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'login_page.dart';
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
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('服务器'),
            subtitle: Text(services.client.server),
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
