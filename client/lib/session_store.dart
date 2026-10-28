import 'dart:math';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'emby/emby_client.dart';

/// 保存服务器地址（含最近用过的几个）、用户名、登录令牌、本机设备 ID 和界面偏好。不保存密码。
class SessionStore {
  static const _server = 'server';
  static const _userId = 'userId';
  static const _token = 'token';
  static const _deviceId = 'deviceId';
  static const _viewId = 'viewId';
  static const _themeMode = 'themeMode';
  static const _user = 'userName';
  static const _servers = 'recentServers';
  static const _importSettings = 'importSettings';
  static const _unifiedTags = 'unifiedTags';
  static const _playerPrefs = 'playerPrefs';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<String> deviceId() async {
    final prefs = await _prefs;
    var id = prefs.getString(_deviceId);
    if (id == null) {
      final r = Random.secure();
      id = List.generate(
        16,
        (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString(_deviceId, id);
    }
    return id;
  }

  Future<String?> lastServer() async => (await _prefs).getString(_server);

  /// 读取已保存的登录状态；没有时返回 null。
  Future<EmbyClient?> restore() async {
    final prefs = await _prefs;
    final server = prefs.getString(_server);
    final token = prefs.getString(_token);
    final userId = prefs.getString(_userId);
    if (server == null || token == null || userId == null) return null;
    return EmbyClient(
      server: server,
      deviceId: await deviceId(),
      userId: userId,
      token: token,
    );
  }

  /// [userName] 只在用密码登录时传；换地址沿用令牌时不变。
  Future<void> save(EmbyClient client, {String? userName}) async {
    final prefs = await _prefs;
    await prefs.setString(_server, client.server);
    await prefs.setString(_userId, client.userId);
    await prefs.setString(_token, client.token);
    if (userName != null) await prefs.setString(_user, userName);
    // 最近用过的地址：在家（内网）和在外面（Tailscale）来回切换时，登录页点一下就能填上
    final servers = <String>{
      client.server,
      ...?prefs.getStringList(_servers),
    }.take(5).toList();
    await prefs.setStringList(_servers, servers);
  }

  Future<String?> lastUser() async => (await _prefs).getString(_user);

  Future<List<String>> recentServers() async =>
      (await _prefs).getStringList(_servers) ?? const [];

  /// 还留着的登录令牌（不管地址）。同一台 Emby 换个地址访问时令牌仍然有效，换地址不用重输密码。
  Future<({String userId, String token})?> savedToken() async {
    final prefs = await _prefs;
    final userId = prefs.getString(_userId);
    final token = prefs.getString(_token);
    if (userId == null || token == null) return null;
    return (userId: userId, token: token);
  }

  Future<void> clear() async {
    final prefs = await _prefs;
    await prefs.remove(_userId);
    await prefs.remove(_token);
  }

  Future<String?> viewId() async => (await _prefs).getString(_viewId);

  Future<void> saveViewId(String id) async =>
      (await _prefs).setString(_viewId, id);

  /// 深浅色偏好是本机的事，退出登录（[clear]）时保留。
  Future<ThemeMode> themeMode() async {
    final name = (await _prefs).getString(_themeMode);
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> saveThemeMode(ThemeMode mode) async =>
      (await _prefs).setString(_themeMode, mode.name);

  /// 是否用整理后的标签。默认关：映射表要用户核对过才启用（P3 设计决定第 3 条）。
  Future<bool> unifiedTags() async =>
      (await _prefs).getBool(_unifiedTags) ?? false;

  Future<void> saveUnifiedTags(bool on) async =>
      (await _prefs).setBool(_unifiedTags, on);

  /// 导入与刮削的设置（JSON，见 ImportSettings）。代理、翻译密钥也在里面，只存在本机。
  Future<String?> importSettings() async =>
      (await _prefs).getString(_importSettings);

  Future<void> saveImportSettings(String json) async =>
      (await _prefs).setString(_importSettings, json);

  /// 播放器偏好（字幕样式、音量，JSON，见 ui/player_prefs.dart）。和深浅色一样是本机的事，退出登录时保留。
  Future<String?> playerPrefs() async => (await _prefs).getString(_playerPrefs);

  Future<void> savePlayerPrefs(String json) async =>
      (await _prefs).setString(_playerPrefs, json);
}
