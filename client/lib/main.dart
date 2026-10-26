import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'emby/emby_client.dart';
import 'session_store.dart';
import 'ui/library_page.dart';
import 'ui/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final store = SessionStore();
  final client = await store.restore();
  runApp(LocalEmbyApp(store: store, client: client));
}

class LocalEmbyApp extends StatelessWidget {
  const LocalEmbyApp({super.key, required this.store, this.client});

  final SessionStore store;
  final EmbyClient? client;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'localemby',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: client == null
          ? LoginPage(store: store)
          : LibraryPage(store: store, client: client!),
    );
  }
}
