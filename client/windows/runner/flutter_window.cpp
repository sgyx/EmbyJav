#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {

// DWM 窗口属性的编号（DWMWINDOWATTRIBUTE）。直接写数字：老的 Windows SDK 里没有这几个名字。
// 改标题栏、边框、标题文字颜色要 Windows 11（22000）以上；Windows 10 上设置会失败，只剩深浅色。
constexpr DWORD kUseImmersiveDarkMode = 20;
constexpr DWORD kBorderColor = 34;
constexpr DWORD kCaptionColor = 35;
constexpr DWORD kTextColor = 36;

// Dart 传过来的整数：小的是 int32，大的是 int64，两种都要认
int ReadInt(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return 0;
  if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (const auto* v = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*v);
  }
  return 0;
}

bool ReadBool(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return false;
  const auto* v = std::get_if<bool>(&it->second);
  return v != nullptr && *v;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // 和安卓、Mac 同一个通道名（lib/platform.dart）；Windows 这边只管标题栏颜色
  platform_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "embyjav/platform",
          &flutter::StandardMethodCodec::GetInstance());
  platform_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setTitleBarColor") {
          result->NotImplemented();
          return;
        }
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (args == nullptr) {
          result->Error("bad_args", "setTitleBarColor needs a map");
          return;
        }
        title_bar_color_ = RGB(ReadInt(*args, "r"), ReadInt(*args, "g"),
                               ReadInt(*args, "b"));
        title_text_color_ = RGB(ReadInt(*args, "tr"), ReadInt(*args, "tg"),
                                ReadInt(*args, "tb"));
        title_bar_dark_ = ReadBool(*args, "dark") ? TRUE : FALSE;
        has_title_bar_color_ = true;
        ApplyTitleBarColor();
        result->Success(flutter::EncodableValue(true));
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ApplyTitleBarColor() {
  HWND hwnd = GetHandle();
  if (!has_title_bar_color_ || hwnd == nullptr) return;
  // 先切深浅色：Windows 10 不能改颜色，至少标题栏是深色的
  DwmSetWindowAttribute(hwnd, kUseImmersiveDarkMode, &title_bar_dark_,
                        sizeof(title_bar_dark_));
  DwmSetWindowAttribute(hwnd, kCaptionColor, &title_bar_color_,
                        sizeof(title_bar_color_));
  DwmSetWindowAttribute(hwnd, kBorderColor, &title_bar_color_,
                        sizeof(title_bar_color_));
  DwmSetWindowAttribute(hwnd, kTextColor, &title_text_color_,
                        sizeof(title_text_color_));
}

void FlutterWindow::OnDestroy() {
  platform_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED: {
      // 基类按系统深浅色重设标题栏；界面可能手动固定了深色或浅色，再套回界面的颜色
      LRESULT handled = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      ApplyTitleBarColor();
      return handled;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
