// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "single_instance.h"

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

  // Show mode (P7): the app asks for the frame it needs; the change is made here, on the
  // window's own thread.
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "ecoframes/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        // 0.45.2 (P12p): a question opens while another window is over this one (the projector's own
        // window on the same screen): this window to the front.
        if (call.method_name() == "front") {
          result->Success(flutter::EncodableValue(BringToFront(GetHandle())));
          return;
        }
        if (call.method_name() != "apply") {
          result->NotImplemented();
          return;
        }
        bool locked = false;
        bool full_screen = false;
        if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
          auto flag = [args](const char* key) {
            auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return false;
            const bool* b = std::get_if<bool>(&it->second);
            return b != nullptr && *b;
          };
          locked = flag("locked");
          full_screen = flag("fullScreen");
        }
        ApplyWindowMode(locked, full_screen);
        result->Success(flutter::EncodableValue(WindowReport()));
      });

  source_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "ecoframes/source",
      &flutter::StandardMethodCodec::GetInstance());
  source_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleSourceCall(call, std::move(result));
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

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  source_channel_ = nullptr;
  if (source_view_ != nullptr) {
    ::DestroyWindow(source_view_);
    source_view_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Show mode (P7): no resize, maximise or restore from the system menu, the title bar or the
  // keyboard (Alt+Space); minimise still works, and restoring a minimised window. Full screen
  // also keeps the window where it is.
  if (message == WM_SYSCOMMAND && (locked_ || full_screen_)) {
    const UINT command = static_cast<UINT>(wparam & 0xFFF0);
    if (command == SC_SIZE || command == SC_MAXIMIZE ||
        (command == SC_RESTORE && !::IsIconic(hwnd)) ||
        (full_screen_ && command == SC_MOVE)) {
      return 0;
    }
  }
  // P11k: a second start of the app (or --quit) brings this window to the front.
  if (message == SingleInstance::ActivateMessage()) {
    if (::IsIconic(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
    ::SetForegroundWindow(hwnd);
    return 0;
  }
  if (message == WM_DISPLAYCHANGE && full_screen_) {
    FitToMainDisplay(hwnd);
  }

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
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

// 0.45.2 (P12p): restored when minimized, above the other windows, and the foreground window when
// Windows allows it. Windows gives the foreground only to the process that had the last input (the
// key may have gone to mpv's window): the input is shared with the foreground window's thread for
// the call, and the taskbar button flashes when it still refuses. True when this window is in front.
bool FlutterWindow::BringToFront(HWND hwnd) {
  if (hwnd == nullptr) return false;
  if (::IsIconic(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
  HWND fg = ::GetForegroundWindow();
  if (fg == hwnd) return true;
  const DWORD me = ::GetCurrentThreadId();
  const DWORD other = fg != nullptr ? ::GetWindowThreadProcessId(fg, nullptr) : 0;
  const bool attached = other != 0 && other != me && ::AttachThreadInput(me, other, TRUE);
  ::SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
  ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
  ::BringWindowToTop(hwnd);
  ::SetForegroundWindow(hwnd);
  if (attached) ::AttachThreadInput(me, other, FALSE);
  const bool front = ::GetForegroundWindow() == hwnd;
  if (!front) {
    FLASHWINFO flash = {sizeof(FLASHWINFO), hwnd, FLASHW_TRAY | FLASHW_TIMERNOFG, 0, 0};
    ::FlashWindowEx(&flash);
  }
  return front;
}

// ---- Show mode (P7, the design notes of the player "Show mode") ------------------------------------------

LONG_PTR FlutterWindow::WithLock(LONG_PTR style) const {
  return locked_ ? (style & ~static_cast<LONG_PTR>(WS_THICKFRAME | WS_MAXIMIZEBOX))
                 : (style | WS_THICKFRAME | WS_MAXIMIZEBOX);
}

void FlutterWindow::ApplyWindowMode(bool locked, bool full_screen) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  locked_ = locked;
  if (full_screen && !full_screen_) {
    EnterFullScreen(hwnd);
  } else if (!full_screen && full_screen_) {
    LeaveFullScreen(hwnd);
  } else if (!full_screen_) {
    // Only the frame changes: the window keeps its place and its size (the client area grows by
    // the resize border's width when it goes).
    ::SetWindowLongPtr(hwnd, GWL_STYLE, WithLock(::GetWindowLongPtr(hwnd, GWL_STYLE)));
    ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }
}

void FlutterWindow::EnterFullScreen(HWND hwnd) {
  saved_style_ = ::GetWindowLongPtr(hwnd, GWL_STYLE);
  saved_ex_style_ = ::GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  saved_placement_.length = sizeof(WINDOWPLACEMENT);
  ::GetWindowPlacement(hwnd, &saved_placement_);
  if (::IsZoomed(hwnd) || ::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  full_screen_ = true;
  ::SetWindowLongPtr(hwnd, GWL_STYLE,
                     saved_style_ & ~static_cast<LONG_PTR>(WS_CAPTION | WS_THICKFRAME |
                                                           WS_MAXIMIZE | WS_MINIMIZE));
  ::SetWindowLongPtr(hwnd, GWL_EXSTYLE,
                     saved_ex_style_ & ~static_cast<LONG_PTR>(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE |
                                                              WS_EX_CLIENTEDGE | WS_EX_STATICEDGE));
  FitToMainDisplay(hwnd);
}

void FlutterWindow::LeaveFullScreen(HWND hwnd) {
  full_screen_ = false;
  ::SetWindowLongPtr(hwnd, GWL_STYLE,
                     WithLock(saved_style_ & ~static_cast<LONG_PTR>(WS_MAXIMIZE | WS_MINIMIZE)));
  ::SetWindowLongPtr(hwnd, GWL_EXSTYLE, saved_ex_style_);
  ::SetWindowPlacement(hwnd, &saved_placement_);
  ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

void FlutterWindow::FitToMainDisplay(HWND hwnd) {
  // The main display: the laptop's own screen (the pre-show checks want the projector extended,
  // never the main display). Not topmost: mpv's full-screen window on the projector, the Open and
  // Save dialogs and other programs stay reachable.
  HMONITOR monitor = ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info = {sizeof(MONITORINFO)};
  if (!::GetMonitorInfo(monitor, &info)) {
    return;
  }
  const RECT& r = info.rcMonitor;
  ::SetWindowPos(hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

flutter::EncodableMap FlutterWindow::WindowReport() {
  HWND hwnd = GetHandle();
  RECT r = {0, 0, 0, 0};
  LONG_PTR style = 0;
  if (hwnd != nullptr) {
    ::GetWindowRect(hwnd, &r);
    style = ::GetWindowLongPtr(hwnd, GWL_STYLE);
  }
  return flutter::EncodableMap{
      {flutter::EncodableValue("locked"), flutter::EncodableValue(locked_)},
      {flutter::EncodableValue("fullScreen"), flutter::EncodableValue(full_screen_)},
      {flutter::EncodableValue("resizable"), flutter::EncodableValue((style & WS_THICKFRAME) != 0)},
      {flutter::EncodableValue("left"), flutter::EncodableValue(static_cast<int32_t>(r.left))},
      {flutter::EncodableValue("top"), flutter::EncodableValue(static_cast<int32_t>(r.top))},
      {flutter::EncodableValue("width"), flutter::EncodableValue(static_cast<int32_t>(r.right - r.left))},
      {flutter::EncodableValue("height"), flutter::EncodableValue(static_cast<int32_t>(r.bottom - r.top))},
  };
}
// ---- The source viewer's picture (P11b) --------------------------------------------------------

namespace {

constexpr const wchar_t kSourceViewClass[] = L"EcoFramesSourceView";

int32_t IntArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return 0;
  if (const int32_t* i = std::get_if<int32_t>(&it->second)) return *i;
  if (const int64_t* l = std::get_if<int64_t>(&it->second)) return static_cast<int32_t>(*l);
  if (const double* d = std::get_if<double>(&it->second)) return static_cast<int32_t>(*d);
  return 0;
}

bool BoolArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return false;
  const bool* b = std::get_if<bool>(&it->second);
  return b != nullptr && *b;
}

}  // namespace

void FlutterWindow::HandleSourceCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    result->Error("no_window", "the operator window is not there");
    return;
  }
  const std::string& method = call.method_name();
  if (method == "create") {
    if (source_view_ == nullptr || !::IsWindow(source_view_)) {
      static bool registered = false;
      if (!registered) {
        WNDCLASSEXW wc = {sizeof(WNDCLASSEXW)};
        wc.lpfnWndProc = ::DefWindowProcW;
        wc.hInstance = ::GetModuleHandle(nullptr);
        wc.hbrBackground = static_cast<HBRUSH>(::GetStockObject(BLACK_BRUSH));
        wc.lpszClassName = kSourceViewClass;
        ::RegisterClassExW(&wc);
        registered = true;
      }
      source_view_ = ::CreateWindowExW(
          WS_EX_NOPARENTNOTIFY, kSourceViewClass, L"source viewer",
          WS_CHILD | WS_CLIPSIBLINGS | WS_CLIPCHILDREN | WS_DISABLED, 0, 0, 16, 9, hwnd, nullptr,
          ::GetModuleHandle(nullptr), nullptr);
    }
    if (source_view_ == nullptr) {
      result->Error("create_failed", "CreateWindowEx failed");
      return;
    }
    // A window handle fits in 32 bits on Windows (mpv's --wid wants it as a positive number).
    result->Success(flutter::EncodableValue(
        static_cast<int64_t>(reinterpret_cast<uintptr_t>(source_view_) & 0xFFFFFFFFu)));
    return;
  }
  if (method == "place") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (source_view_ == nullptr || args == nullptr) {
      result->Success();
      return;
    }
    const bool visible = BoolArg(*args, "visible");
    const int w = IntArg(*args, "w"), h = IntArg(*args, "h");
    if (!visible || w <= 0 || h <= 0) {
      ::ShowWindow(source_view_, SW_HIDE);
    } else {
      // Above the Flutter view (its sibling), in the view's (= this window's client) pixels.
      ::SetWindowPos(source_view_, HWND_TOP, IntArg(*args, "x"), IntArg(*args, "y"), w, h,
                     SWP_NOACTIVATE | SWP_SHOWWINDOW);
    }
    result->Success();
    return;
  }
  if (method == "destroy") {
    if (source_view_ != nullptr) {
      ::DestroyWindow(source_view_);
      source_view_ = nullptr;
    }
    result->Success();
    return;
  }
  result->NotImplemented();
}
