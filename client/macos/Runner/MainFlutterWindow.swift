import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // 标题栏透明、界面铺满整个窗口：系统标题栏不再是一条和界面不搭的灰条（用户 2026-10-30）。
    // 红黄绿按钮还在左上角原位，Flutter 那边在顶部留出 28 点的同色空条（lib/ui/window_chrome.dart）。
    // 拖动窗口、双击放大照旧：透明的标题栏还在最上层接这些操作。
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.styleMask.insert(.fullSizeContentView)

    // lib/platform.dart 的 openWeb：沙盒里不能直接起 /usr/bin/open，用 NSWorkspace 打开网页。
    // 只要这一件事，不为它引 url_launcher（和安卓的 MainActivity.kt 一样自己写）
    let channel = FlutterMethodChannel(
      name: "embyjav/platform", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "setTitleBarColor", let args = call.arguments as? [String: Any] {
        // 窗口底色和深浅外观跟着界面：拖动改窗口大小时露出的底色、红黄绿按钮的样子都和界面一致
        func c(_ key: String) -> CGFloat { CGFloat((args[key] as? Int) ?? 0) / 255 }
        self?.backgroundColor = NSColor(srgbRed: c("r"), green: c("g"), blue: c("b"), alpha: 1)
        self?.appearance = NSAppearance(named: (args["dark"] as? Bool) == true ? .darkAqua : .aqua)
        result(true)
      } else if call.method == "openWeb",
        let args = call.arguments as? [String: Any],
        let raw = args["url"] as? String,
        let url = URL(string: raw)
      {
        result(NSWorkspace.shared.open(url))
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    // 全屏时系统标题栏会藏起来，告诉 Flutter 把顶部留的空条也收起（lib/platform.dart 的 windowFullscreen）
    for (name, value) in [
      (NSWindow.didEnterFullScreenNotification, true),
      (NSWindow.didExitFullScreenNotification, false),
    ] {
      NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { _ in
        channel.invokeMethod("fullscreenChanged", arguments: value)
      }
    }

    super.awakeFromNib()
  }
}
