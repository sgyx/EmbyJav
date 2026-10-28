import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:localemby/main.dart' as app;
import 'package:localemby/ui/theme.dart';
import 'package:localemby/ui/widgets.dart';

/// 界面巡检：在真实的 macOS App 里（真字体、真网络）依次打开各页面，每到一处把整个画面存成 PNG。
/// 不直接跑，用 run_tour.sh：它负责起假 Emby（demo_emby.py）、临时改登录地址、收截图、还原。
/// 排版尺寸在这里指定（桌面 1280×820、手机 390×844），和 Mac 窗口实际多大无关。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('tour', (tester) async {
    Future<void> wait(int ms) async {
      await tester.runAsync(() => Future.delayed(Duration(milliseconds: ms)));
      await tester.pump();
    }

    Future<void> shot(String name) async {
      await wait(1800);
      // 没有录屏权限时 screencapture 用不了，直接把整窗的画面渲染成 PNG（沙盒里的临时目录）
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      final box = tester
          .renderObjectList<RenderRepaintBoundary>(find.byType(RepaintBoundary))
          .firstWhere(
            (b) =>
                (b.size.width - size.width).abs() < 1 &&
                (b.size.height - size.height).abs() < 1,
          );
      final bytes = await tester.runAsync(() async {
        final image = await box.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      final dir = Directory('${Directory.systemTemp.path}/embyjav_shots')
        ..createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(bytes!);
      // ignore: avoid_print
      print('SHOT $name ${dir.path}');
    }

    Future<void> tap(Finder f) async {
      await tester.tap(f.first, warnIfMissed: false);
      await wait(1200);
    }

    Future<void> back() async {
      await tap(find.byType(BackGlassButton));
    }

    tester.view.physicalSize = const Size(1280 * 2, 820 * 2);
    tester.view.devicePixelRatio = 2;
    app.main();
    await wait(5000);
    await shot('start');
    for (var i = 0; i < 20 && find.text('首页').evaluate().isEmpty; i++) {
      await wait(1000);
    }
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      themeModeSetting.value = mode;
      await wait(800);
      final m = mode.name;
      await tap(find.text('首页'));
      await shot('$m-home');
      await tap(find.byType(PosterCard));
      await shot('$m-detail');
      await back();
      await tap(find.text('片库'));
      await shot('$m-library');
      // 多段片：带「多段」角标的卡片
      await tap(
        find.ancestor(of: find.text('多段'), matching: find.byType(PosterCard)),
      );
      await shot('$m-detail-multi');
      await back();
      await tap(find.text('演员'));
      await shot('$m-actors');
      await tap(find.text('厂牌'));
      await shot('$m-studios');
      await tap(find.text('VR'));
      await shot('$m-vr');
      await tap(find.text('设置'));
      await shot('$m-settings');
    }
    // 手机竖屏：窗口不变，只把画面按 390 宽排版
    themeModeSetting.value = ThemeMode.dark;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    await wait(1500);
    await tap(find.text('首页'));
    await shot('phone-home');
    await tap(find.byType(PosterCard));
    await shot('phone-detail');
    await back();
    await tap(find.byIcon(Icons.settings_outlined));
    await shot('phone-settings');
    await tap(find.text('片库'));
    await shot('phone-library');
  });
}
