import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/emby_client.dart';

/// 导入后「通知 Emby 扫描、等它扫完」：假 Emby 走真的 HTTP。
/// 要真的发请求，不能和 testWidgets 放在一个文件里。
void main() {
  late HttpServer server;
  late EmbyClient client;

  // 假 Emby 的状态：扫描任务、通知了几次、各接口回什么
  var refreshes = 0;
  var refreshStatus = 204;
  var tasksStatus = 200;
  var state = 'Idle';
  String? lastEnd = '2026-10-29T11:49:51Z';

  /// 通知扫描之后第几次查任务状态；[onPoll] 在每次查之前改任务状态，模拟扫描的进展。
  var polls = 0;
  void Function() onPoll = () {};

  setUp(() async {
    refreshes = 0;
    refreshStatus = 204;
    tasksStatus = 200;
    state = 'Idle';
    lastEnd = '2026-10-29T11:49:51Z';
    polls = 0;
    onPoll = () {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final res = r.response;
      if (r.uri.path == '/emby/Library/Refresh' && r.method == 'POST') {
        refreshes++;
        res.statusCode = refreshStatus;
        if (refreshStatus == 204) state = 'Running';
      } else if (r.uri.path == '/emby/ScheduledTasks') {
        if (refreshes > 0) {
          polls++;
          onPoll();
        }
        res.statusCode = tasksStatus;
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode([
            {'Key': 'RefreshGuide', 'State': 'Idle'},
            {
              'Name': 'Scan media library',
              'Key': 'RefreshLibrary',
              'State': state,
              'LastExecutionResult': {'EndTimeUtc': ?lastEnd},
            },
          ]),
        );
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
    client = EmbyClient(
      server: 'http://127.0.0.1:${server.port}',
      deviceId: 't',
      userId: 'u',
      token: 'tk',
    );
  });

  tearDown(() => server.close(force: true));

  const fast = Duration(milliseconds: 10);

  test('读扫描任务的状态', () async {
    final s = await client.libraryScanState();
    expect(s!.running, isFalse);
    expect(s.lastEnd, '2026-10-29T11:49:51Z');
  });

  test('通知扫描后，等任务跑完、结束时间变了才算扫完', () async {
    onPoll = () {
      // 第 1 次查还在跑；第 2 次查跑完了
      if (polls == 2) {
        state = 'Idle';
        lastEnd = '2026-10-29T13:11:20Z';
      }
    };
    final ok = await client.refreshLibraryAndWait(interval: fast);
    expect(ok, isTrue);
    expect(refreshes, 1);
    expect(polls, 2);
  });

  test('任务一直没动（还是上次的结束时间）就等到超时，不当成扫完', () async {
    state = 'Idle';
    onPoll = () => state = 'Idle'; // Emby 没开始扫
    final ok = await client.refreshLibraryAndWait(
      interval: fast,
      timeout: const Duration(milliseconds: 200),
    );
    expect(ok, isFalse);
    expect(refreshes, 1);
  });

  test('从没扫过（没有结束时间）的 Emby：第一次扫完也算', () async {
    lastEnd = null;
    onPoll = () {
      state = 'Idle';
      lastEnd = '2026-10-29T13:11:20Z';
    };
    expect(await client.refreshLibraryAndWait(interval: fast), isTrue);
  });

  test('读不到任务状态时照样通知扫描，按超时返回', () async {
    tasksStatus = 403;
    final ok = await client.refreshLibraryAndWait(
      interval: fast,
      timeout: const Duration(milliseconds: 100),
    );
    expect(ok, isFalse);
    expect(refreshes, 1);
  });

  test('通知失败（不是管理员）照常报错', () async {
    refreshStatus = 403;
    await expectLater(
      client.refreshLibraryAndWait(interval: fast),
      throwsA(isA<EmbyException>()),
    );
  });
}
