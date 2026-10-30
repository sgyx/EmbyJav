#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // 标题栏颜色跟着界面（lib/platform.dart 的 setTitleBarColor、lib/ui/window_chrome.dart）。
  // 记下最后一次的颜色：系统换主题色时基类会按系统深浅色重设，要再套一次。
  void ApplyTitleBarColor();
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      platform_channel_;
  bool has_title_bar_color_ = false;
  COLORREF title_bar_color_ = 0;
  COLORREF title_text_color_ = 0;
  BOOL title_bar_dark_ = FALSE;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
