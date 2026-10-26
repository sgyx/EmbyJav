// 连真实 Emby 的检查，默认跳过。用不存在的账号试登录，确认请求能直连到 Emby（应得到 401，而不是代理返回的 502）。
// 用法：flutter test test/login_check_test.dart --dart-define=EMBY=http://100.x.x.x:8096
import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';

const server = String.fromEnvironment('EMBY');

void main() {
  test('登录请求直连 Emby，不经过代理', () async {
    final client = EmbyClient(server: server, deviceId: 'login-check');
    await expectLater(
      client.login('__nobody__', 'x'),
      throwsA(isA<EmbyException>().having((e) => e.status, 'status', 401)),
    );
  }, skip: server.isEmpty ? '未提供 --dart-define=EMBY' : false);
}
