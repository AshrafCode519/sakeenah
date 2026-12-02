#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayCallbackMessage = WM_APP + 101;
constexpr UINT kTrayIconId = 1;

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), wide.data(), len);
  return wide;
}

void CopyTruncatedWide(wchar_t* dest, size_t dest_count,
                       const std::wstring& src) {
  if (dest_count == 0) {
    return;
  }
  size_t max_chars = dest_count - 1;
  if (src.size() <= max_chars) {
    std::wmemcpy(dest, src.c_str(), src.size());
    dest[src.size()] = L'\0';
  } else if (max_chars >= 3) {
    size_t copy_len = max_chars - 3;
    std::wmemcpy(dest, src.c_str(), copy_len);
    dest[copy_len] = L'.';
    dest[copy_len + 1] = L'.';
    dest[copy_len + 2] = L'.';
    dest[max_chars] = L'\0';
  } else {
    dest[0] = L'\0';
  }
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
  SetupNotificationChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupNotificationChannel() {
  notification_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.sakeenah.sakeenah/notifications",
          &flutter::StandardMethodCodec::GetInstance());

  notification_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "showNotification") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          std::string title;
          std::string body;
          auto title_it = args->find(flutter::EncodableValue("title"));
          if (title_it != args->end()) {
            if (const auto* s = std::get_if<std::string>(&title_it->second)) {
              title = *s;
            }
          }
          auto body_it = args->find(flutter::EncodableValue("body"));
          if (body_it != args->end()) {
            if (const auto* s = std::get_if<std::string>(&body_it->second)) {
              body = *s;
            }
          }
          bool ok = ShowSystemNotification(title, body);
          result->Success(flutter::EncodableValue(ok));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::EnsureTrayIcon() {
  if (tray_icon_added_) {
    return;
  }
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  ZeroMemory(&tray_nid_, sizeof(tray_nid_));
  tray_nid_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_nid_.hWnd = hwnd;
  tray_nid_.uID = kTrayIconId;
  tray_nid_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_nid_.uCallbackMessage = kTrayCallbackMessage;
  tray_nid_.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr),
                                MAKEINTRESOURCEW(IDI_APP_ICON));
  if (!tray_nid_.hIcon) {
    tray_nid_.hIcon = ::LoadIconW(nullptr, IDI_APPLICATION);
  }
  tray_nid_.hBalloonIcon = tray_nid_.hIcon;
  CopyTruncatedWide(tray_nid_.szTip,
                    sizeof(tray_nid_.szTip) / sizeof(wchar_t),
                    L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629 - Sakeenah");

  if (::Shell_NotifyIconW(NIM_ADD, &tray_nid_)) {
    tray_icon_added_ = true;
  }
}

bool FlutterWindow::ShowSystemNotification(const std::string& title,
                                           const std::string& body) {
  EnsureTrayIcon();
  if (!tray_icon_added_) {
    return false;
  }

  std::wstring wide_title = title.empty()
      ? std::wstring(L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629")
      : Utf16FromUtf8(title);
  std::wstring wide_body = Utf16FromUtf8(body);

  tray_nid_.uFlags = NIF_INFO | NIF_TIP;
  tray_nid_.dwInfoFlags = NIIF_USER | NIIF_LARGE_ICON;
  CopyTruncatedWide(tray_nid_.szInfoTitle,
                    sizeof(tray_nid_.szInfoTitle) / sizeof(wchar_t),
                    wide_title);
  CopyTruncatedWide(tray_nid_.szInfo,
                    sizeof(tray_nid_.szInfo) / sizeof(wchar_t), wide_body);

  return ::Shell_NotifyIconW(NIM_MODIFY, &tray_nid_) != FALSE;
}

void FlutterWindow::OnDestroy() {
  if (tray_icon_added_) {
    ::Shell_NotifyIconW(NIM_DELETE, &tray_nid_);
    tray_icon_added_ = false;
  }
  notification_channel_.reset();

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
    case kTrayCallbackMessage: {
      const UINT event_id = LOWORD(lparam);
      if (event_id == WM_LBUTTONUP || event_id == WM_LBUTTONDBLCLK ||
          event_id == NIN_BALLOONUSERCLICK) {
        if (::IsIconic(hwnd)) {
          ::ShowWindow(hwnd, SW_RESTORE);
        } else {
          ::ShowWindow(hwnd, SW_SHOW);
        }
        ::SetForegroundWindow(hwnd);
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
