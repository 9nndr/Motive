#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cmath>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT_PTR kResizeTimer = 1;
constexpr double kResizeMs = 350;

RECT WorkArea(HWND hwnd) {
  MONITORINFO info{sizeof(info)};
  ::GetMonitorInfo(::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info);
  return info.rcWork;
}

double Scale(HWND hwnd) {
  return FlutterDesktopGetDpiForMonitor(
             ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST)) /
         96.0;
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

  // AbsentMotion's desk window is 90% of the screen; the phone one is as tall, in a phone's
  // shape, and comes first: the app opens on its home.
  HWND hwnd = GetHandle();
  RECT work = WorkArea(hwnd);
  LONG work_w = work.right - work.left, work_h = work.bottom - work.top;
  desk_size_ = {LONG(work_w * 0.9), LONG(work_h * 0.9)};
  phone_size_ = {std::min(LONG(480 * Scale(hwnd)), desk_size_.cy / 2),
                 desk_size_.cy};
  ::SetWindowPos(hwnd, nullptr, work.left + (work_w - phone_size_.cx) / 2,
                 work.top + (work_h - phone_size_.cy) / 2, phone_size_.cx,
                 phone_size_.cy, SWP_NOZORDER | SWP_NOACTIVATE);

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "motive/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, Result result) {
    const auto* phone = std::get_if<bool>(call.arguments());
    if (call.method_name() == "setPhone" && phone) {
      SetPhone(*phone, std::move(result));
    } else {
      result->NotImplemented();
    }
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

void FlutterWindow::SetPhone(bool phone, Result result) {
  HWND hwnd = GetHandle();
  if (phone != phone_) {
    if (::IsZoomed(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
    RECT now;
    ::GetWindowRect(hwnd, &now);
    // The shape being left keeps its size, unless a resize to it was still running.
    if (!resizing_) {
      (phone ? desk_size_ : phone_size_) = {now.right - now.left,
                                            now.bottom - now.top};
    }
    phone_ = phone;
    // Grow or shrink about the window's center, kept on its screen.
    RECT work = WorkArea(hwnd);
    SIZE size = phone ? phone_size_ : desk_size_;
    size.cx = std::min(size.cx, work.right - work.left);
    size.cy = std::min(size.cy, work.bottom - work.top);
    LONG left = std::clamp((now.left + now.right - size.cx) / 2, work.left,
                           work.right - size.cx);
    LONG top = std::clamp((now.top + now.bottom - size.cy) / 2, work.top,
                          work.bottom - size.cy);
    from_ = now;
    to_ = {left, top, left + size.cx, top + size.cy};
    resize_start_ = ::GetTickCount64();
    resizing_ = true;
    ::SetTimer(hwnd, kResizeTimer, 15, nullptr);
  }
  if (!resizing_) {
    result->Success();
    return;
  }
  // A newer shape takes over from one still resizing.
  if (pending_) pending_->Success();
  pending_ = std::move(result);
}

// One step of an eased 0.35 s resize.
void FlutterWindow::StepResize() {
  double t = std::min(1.0, (::GetTickCount64() - resize_start_) / kResizeMs);
  double k = t < 0.5 ? 4 * t * t * t : 1 - std::pow(-2 * t + 2, 3) / 2;
  auto at = [k](LONG a, LONG b) { return LONG(std::lround(a + (b - a) * k)); };
  RECT r{at(from_.left, to_.left), at(from_.top, to_.top),
         at(from_.right, to_.right), at(from_.bottom, to_.bottom)};
  ::SetWindowPos(GetHandle(), nullptr, r.left, r.top, r.right - r.left,
                 r.bottom - r.top, SWP_NOZORDER | SWP_NOACTIVATE);
  if (t < 1) return;
  ::KillTimer(GetHandle(), kResizeTimer);
  resizing_ = false;
  if (pending_) {
    pending_->Success();
    pending_.reset();
  }
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_TIMER:
      if (wparam == kResizeTimer) {
        StepResize();
        return 0;
      }
      break;
    case WM_GETMINMAXINFO: {
      // The editor's desk layout starts at 900 dp wide; while resizing, any size goes.
      double s = Scale(hwnd);
      bool small = phone_ || resizing_;
      reinterpret_cast<MINMAXINFO*>(lparam)->ptMinTrackSize = {
          LONG((small ? 360 : 920) * s), LONG(560 * s)};
      return 0;
    }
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
