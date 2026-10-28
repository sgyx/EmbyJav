import 'dart:math';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'emby/emby_client.dart';

/// 保存服务器地址、登录令牌、本机设备 ID 和界面偏好。不保存密码。
class SessionStore {
  static const _server = 'server';
  static const _userId = 'userId';
  static const _token = 'token';
  static const _deviceId = 'deviceId';
  static const _viewId = 'viewId';
  static const _themeMode = 'themeMode';
  static const _unifiedTags = 'unifiedTags';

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

  Future<void> save(EmbyClient client) async {
    final prefs = await _prefs;
    await prefs.setString(_server, client.server);
    await prefs.setString(_userId, client.userId);
    await prefs.setString(_token, client.token);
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
}
