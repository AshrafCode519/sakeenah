#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayCallbackMessage = WM_APP + 101;
constexpr UINT kWakeUpExistingInstanceMsg = WM_APP + 102;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayMenuShow = 2001;
constexpr UINT kTrayMenuTestNotify = 2002;
constexpr UINT kTrayMenuExit = 2003;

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
    // Avoid splitting a UTF-16 surrogate pair across truncation boundary.
    if (copy_len > 0 && src[copy_len - 1] >= 0xD800 &&
        src[copy_len - 1] <= 0xDBFF) {
      copy_len--;
    }
    std::wmemcpy(dest, src.c_str(), copy_len);
    dest[copy_len] = L'.';
    dest[copy_len + 1] = L'.';
    dest[copy_len + 2] = L'.';
    dest[copy_len + 3] = L'\0';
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
  SetupWindowChannel();
  EnsureTrayIcon();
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
        } else if (call.method_name() == "setTrayBehavior") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            auto it = args->find(flutter::EncodableValue("minimizeToTray"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<bool>(&it->second)) {
                minimize_to_tray_ = *val;
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "updateTrayStatus") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            EnsureTrayIcon();
            auto tip_it = args->find(flutter::EncodableValue("tooltip"));
            if (tip_it != args->end() && tray_icon_added_) {
              if (const auto* s = std::get_if<std::string>(&tip_it->second)) {
                const std::wstring wide_tip = Utf16FromUtf8(*s);
                if (!wide_tip.empty()) {
                  tray_nid_.uFlags = NIF_TIP;
                  CopyTruncatedWide(
                      tray_nid_.szTip,
                      sizeof(tray_nid_.szTip) / sizeof(wchar_t),
                      wide_tip);
                  ::Shell_NotifyIconW(NIM_MODIFY, &tray_nid_);
                }
              }
            }
            auto line_it = args->find(flutter::EncodableValue("nextPrayerLine"));
            if (line_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&line_it->second)) {
                tray_next_prayer_line_ = Utf16FromUtf8(*s);
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "exitApp") {
          force_close_ = true;
          HWND hwnd = GetHandle();
          if (hwnd) {
            ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
          }
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::SetupWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.sakeenah.sakeenah/window",
          &flutter::StandardMethodCodec::GetInstance());

  HWND initial_hwnd = GetHandle();
  last_maximized_ = initial_hwnd != nullptr && ::IsZoomed(initial_hwnd) != FALSE;

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (call.method_name() == "startDragging") {
          if (hwnd) {
            ::ReleaseCapture();
            ::SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "minimize") {
          if (hwnd) {
            ::ShowWindow(hwnd, SW_MINIMIZE);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "toggleMaximize") {
          bool maximized = false;
          if (hwnd) {
            const bool was_zoomed = ::IsZoomed(hwnd) != FALSE;
            ::ShowWindow(hwnd, was_zoomed ? SW_RESTORE : SW_MAXIMIZE);
            maximized = ::IsZoomed(hwnd) != FALSE;
          }
          result->Success(flutter::EncodableValue(maximized));
        } else if (call.method_name() == "isMaximized") {
          result->Success(flutter::EncodableValue(
              hwnd != nullptr && ::IsZoomed(hwnd) != FALSE));
        } else if (call.method_name() == "close") {
          if (hwnd) {
            ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "setDarkMode") {
          if (hwnd) {
            // Keep immersive dark border enabled to harmonize with emerald/dark chrome.
            Win32Window::SetImmersiveDarkMode(hwnd, true);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "setWindowTitle") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args && hwnd) {
            auto title_it = args->find(flutter::EncodableValue("title"));
            if (title_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&title_it->second)) {
                const std::wstring wide = Utf16FromUtf8(*s);
                if (!wide.empty()) {
                  ::SetWindowTextW(hwnd, wide.c_str());
                }
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "openExternal") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          bool ok = false;
          if (args) {
            auto target_it = args->find(flutter::EncodableValue("target"));
            if (target_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&target_it->second)) {
                const std::wstring wide = Utf16FromUtf8(*s);
                const bool is_http =
                    wide.rfind(L"https://", 0) == 0 ||
                    wide.rfind(L"http://", 0) == 0;
                const bool is_existing_path =
                    !wide.empty() &&
                    ::GetFileAttributesW(wide.c_str()) != INVALID_FILE_ATTRIBUTES;
                if (is_http || is_existing_path) {
                  HINSTANCE res = ::ShellExecuteW(
                      hwnd, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
                  ok = reinterpret_cast<INT_PTR>(res) > 32;
                }
              }
            }
          }
          result->Success(flutter::EncodableValue(ok));
        } else if (call.method_name() == "showSystemMenu") {
          if (hwnd) {
            HMENU menu = ::GetSystemMenu(hwnd, FALSE);
            if (menu) {
              const bool zoomed = ::IsZoomed(hwnd) != FALSE;
              ::EnableMenuItem(
                  menu, SC_RESTORE,
                  MF_BYCOMMAND | (zoomed ? MF_ENABLED : MF_GRAYED));
              ::EnableMenuItem(
                  menu, SC_MOVE,
                  MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
              ::EnableMenuItem(
                  menu, SC_SIZE,
                  MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
              ::EnableMenuItem(menu, SC_MINIMIZE, MF_BYCOMMAND | MF_ENABLED);
              ::EnableMenuItem(
                  menu, SC_MAXIMIZE,
                  MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
              ::EnableMenuItem(menu, SC_CLOSE, MF_BYCOMMAND | MF_ENABLED);
              POINT pt{};
              ::GetCursorPos(&pt);
              ::SetForegroundWindow(hwnd);
              const BOOL cmd = ::TrackPopupMenu(
                  menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd,
                  nullptr);
              ::PostMessageW(hwnd, WM_NULL, 0, 0);
              if (cmd > 0) {
                ::PostMessageW(hwnd, WM_SYSCOMMAND, static_cast<WPARAM>(cmd), 0);
              }
            }
          }
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::NotifyWindowStateChanged(HWND hwnd) {
  if (!window_channel_ || !flutter_controller_ || !hwnd) {
    return;
  }
  const bool zoomed = ::IsZoomed(hwnd) != FALSE;
  if (zoomed == last_maximized_) {
    return;
  }
  last_maximized_ = zoomed;
  flutter::EncodableMap args;
  args[flutter::EncodableValue("isMaximized")] =
      flutter::EncodableValue(zoomed);
  window_channel_->InvokeMethod(
      "onWindowStateChanged",
      std::make_unique<flutter::EncodableValue>(std::move(args)));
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

void FlutterWindow::RestoreFromTray() {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayContextMenu() {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  HMENU menu = ::CreatePopupMenu();
  if (!menu) {
    return;
  }

  if (!tray_next_prayer_line_.empty()) {
    ::AppendMenuW(menu, MF_STRING | MF_DISABLED | MF_GRAYED, 0,
                  tray_next_prayer_line_.c_str());
    ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  }

  ::AppendMenuW(menu, MF_STRING, kTrayMenuShow,
                L"\u0641\u062A\u062D \u0633\u064E\u0643\u0650\u064A\u0646\u0629 - Open Sakeenah");
  ::AppendMenuW(menu, MF_STRING, kTrayMenuTestNotify,
                L"\u0625\u0634\u0639\u0627\u0631 \u062A\u062C\u0631\u064A\u0628\u064A - Test Notification");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kTrayMenuExit,
                L"\u0625\u063A\u0644\u0627\u0642 \u0646\u0647\u0627\u0626\u064A - Exit");
  ::SetMenuDefaultItem(menu, kTrayMenuShow, FALSE);

  POINT pt{};
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(hwnd);
  ::TrackPopupMenu(menu, TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd, nullptr);
  ::PostMessageW(hwnd, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
}

bool FlutterWindow::ShowSystemNotification(const std::string& title,
                                           const std::string& body) {
  std::wstring wide_title = title.empty()
      ? std::wstring(L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629")
      : Utf16FromUtf8(title);
  std::wstring wide_body = Utf16FromUtf8(body);
  return ShowSystemNotificationWide(wide_title, wide_body);
}

bool FlutterWindow::ShowSystemNotificationWide(const std::wstring& wide_title,
                                               const std::wstring& wide_body) {
  EnsureTrayIcon();
  if (!tray_icon_added_) {
    return false;
  }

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
  window_channel_.reset();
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
    case WM_SIZE:
      if (wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) {
        NotifyWindowStateChanged(hwnd);
      }
      break;
    case WM_APPCOMMAND: {
      const int app_cmd = static_cast<int>(GET_APPCOMMAND_LPARAM(lparam));
      const char* command_name = nullptr;
      switch (app_cmd) {
        case APPCOMMAND_MEDIA_PLAY_PAUSE:
          command_name = "playPause";
          break;
        case APPCOMMAND_MEDIA_PLAY:
          command_name = "play";
          break;
        case APPCOMMAND_MEDIA_PAUSE:
          command_name = "pause";
          break;
        case APPCOMMAND_MEDIA_STOP:
          command_name = "stop";
          break;
        case APPCOMMAND_MEDIA_NEXTTRACK:
          command_name = "next";
          break;
        case APPCOMMAND_MEDIA_PREVIOUSTRACK:
          command_name = "previous";
          break;
      }
      if (command_name != nullptr && window_channel_ && flutter_controller_) {
        flutter::EncodableMap args;
        args[flutter::EncodableValue("command")] =
            flutter::EncodableValue(std::string(command_name));
        window_channel_->InvokeMethod(
            "onMediaCommand",
            std::make_unique<flutter::EncodableValue>(std::move(args)));
        return TRUE;
      }
      break;
    }
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_QUERYENDSESSION:
      force_close_ = true;
      return TRUE;
    case WM_ENDSESSION:
      if (wparam == TRUE) {
        force_close_ = true;
      }
      break;
    case kWakeUpExistingInstanceMsg:
      RestoreFromTray();
      return 0;
    case WM_CLOSE:
      if (minimize_to_tray_ && !force_close_) {
        EnsureTrayIcon();
        ::ShowWindow(hwnd, SW_HIDE);
        if (!minimized_hint_shown_) {
          minimized_hint_shown_ = true;
          ShowSystemNotificationWide(
              L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629",
              L"\u0627\u0644\u062A\u0637\u0628\u064A\u0642 \u064A\u0639\u0645\u0644 \u0641\u064A \u0627\u0644\u062E\u0644\u0641\u064A\u0629 \u0644\u062A\u0646\u0628\u064A\u0647\u0627\u062A \u0627\u0644\u0635\u0644\u0627\u0629 \u0648\u0627\u0644\u0623\u0630\u0643\u0627\u0631");
        }
        return 0;
      }
      break;
    case WM_COMMAND: {
      const UINT cmd = LOWORD(wparam);
      if (cmd == kTrayMenuShow) {
        RestoreFromTray();
        return 0;
      }
      if (cmd == kTrayMenuTestNotify) {
        ShowSystemNotificationWide(
            L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629",
            L"\u0627\u0644\u0625\u0634\u0639\u0627\u0631\u0627\u062A \u062A\u0639\u0645\u0644 \u0628\u0646\u062C\u0627\u062D \u0641\u064A \u0627\u0644\u062E\u0644\u0641\u064A\u0629");
        return 0;
      }
      if (cmd == kTrayMenuExit) {
        force_close_ = true;
        ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
        return 0;
      }
      break;
    }
    case kTrayCallbackMessage: {
      const UINT event_id = LOWORD(lparam);
      if (event_id == WM_LBUTTONUP || event_id == WM_LBUTTONDBLCLK ||
          event_id == NIN_BALLOONUSERCLICK) {
        RestoreFromTray();
      } else if (event_id == WM_RBUTTONUP || event_id == WM_CONTEXTMENU) {
        ShowTrayContextMenu();
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
