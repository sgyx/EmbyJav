import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // lib/platform.dart 的 openWeb：沙盒里不能直接起 /usr/bin/open，用 NSWorkspace 打开网页。
    // 只要这一件事，不为它引 url_launcher（和安卓的 MainActivity.kt 一样自己写）
    let channel = FlutterMethodChannel(
      name: "embyjav/platform", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "openWeb",
        let args = call.arguments as? [String: Any],
        let raw = args["url"] as? String,
        let url = URL(string: raw)
      {
        result(NSWorkspace.shared.open(url))
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}
