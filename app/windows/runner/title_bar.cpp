#include "title_bar.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <windowsx.h>

#include <memory>
#include <string>

namespace {

constexpr UINT_PTR kSubclassId = 1;

// How much of a maximized window is given up beside an auto-hide taskbar, so
// the pointer can still reach the screen edge that brings the taskbar back.
constexpr int kAutoHideGap = 2;

bool HasAutoHideBar(UINT edge, const RECT& monitor) {
  APPBARDATA data{};
  data.cbSize = sizeof(data);
  data.uEdge = edge;
  data.rc = monitor;
  return ::SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &data) != 0;
}

// Quadruples of l,t,r,b. Anything malformed reads as no regions at all, which
// leaves the area with Flutter.
std::vector<RECT> ReadRects(const flutter::EncodableMap& map, const char* key) {
  std::vector<RECT> rects;
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return rects;
  const auto* v = std::get_if<std::vector<int32_t>>(&it->second);
  if (v == nullptr || v->size() % 4 != 0) return rects;
  for (size_t i = 0; i < v->size(); i += 4) {
    rects.push_back({(*v)[i], (*v)[i + 1], (*v)[i + 2], (*v)[i + 3]});
  }
  return rects;
}

}  // namespace

TitleBar::TitleBar(HWND frame, HWND view,
                   flutter::MethodChannel<flutter::EncodableValue>* channel)
    : frame_(frame), view_(view), channel_(channel) {
  ::SetWindowSubclass(view_, ViewProc, kSubclassId,
                      reinterpret_cast<DWORD_PTR>(this));
}

TitleBar::~TitleBar() {
  ::RemoveWindowSubclass(view_, ViewProc, kSubclassId);
}

LRESULT CALLBACK TitleBar::ViewProc(HWND view, UINT message, WPARAM wparam,
                                    LPARAM lparam, UINT_PTR id,
                                    DWORD_PTR self) {
  if (message == WM_NCHITTEST) {
    const auto* bar = reinterpret_cast<const TitleBar*>(self);
    if (bar->Active() && bar->HitTest(lparam) != HTCLIENT) {
      return HTTRANSPARENT;
    }
  } else if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(view, ViewProc, id);
  }
  return ::DefSubclassProc(view, message, wparam, lparam);
}

bool TitleBar::Active() const {
  return enabled_ &&
         (::GetWindowLongPtr(frame_, GWL_STYLE) & WS_CAPTION) == WS_CAPTION;
}

int TitleBar::FrameThickness() const {
  const UINT dpi = ::GetDpiForWindow(frame_);
  return ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

LRESULT TitleBar::CalcSize(WPARAM wparam, LPARAM lparam) const {
  RECT& rect = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0];
  const LONG window_top = rect.top;

  // Windows works out the side and bottom borders, and keeps drawing the shadow
  // and corners that go with them. Only the caption is taken away.
  const LRESULT result =
      ::DefWindowProc(frame_, WM_NCCALCSIZE, wparam, lparam);
  if (result != 0) return result;
  rect.top = window_top;

  if (::IsZoomed(frame_)) {
    // A maximized window hangs over the screen by the border's thickness.
    rect.top += FrameThickness();

    MONITORINFO info{};
    info.cbSize = sizeof(info);
    if (::GetMonitorInfo(::MonitorFromWindow(frame_, MONITOR_DEFAULTTONEAREST),
                         &info)) {
      const RECT& m = info.rcMonitor;
      if (rect.top <= m.top && HasAutoHideBar(ABE_TOP, m)) {
        rect.top = m.top + kAutoHideGap;
      }
      if (rect.bottom >= m.bottom && HasAutoHideBar(ABE_BOTTOM, m)) {
        rect.bottom = m.bottom - kAutoHideGap;
      }
      if (rect.left <= m.left && HasAutoHideBar(ABE_LEFT, m)) {
        rect.left = m.left + kAutoHideGap;
      }
      if (rect.right >= m.right && HasAutoHideBar(ABE_RIGHT, m)) {
        rect.right = m.right - kAutoHideGap;
      }
    }
  }
  return 0;
}

LRESULT TitleBar::HitTest(LPARAM screen_point) const {
  POINT p = {GET_X_LPARAM(screen_point), GET_Y_LPARAM(screen_point)};
  ::ScreenToClient(frame_, &p);
  RECT client;
  ::GetClientRect(frame_, &client);
  if (!::PtInRect(&client, p)) return HTCLIENT;

  // The top border is inside the client area now, so it is ours to answer for.
  // The other three are still outside it and still Windows'.
  if (!::IsZoomed(frame_)) {
    const int border = FrameThickness();
    if (p.y < border) {
      if (p.x < border) return HTTOPLEFT;
      if (p.x >= client.right - border) return HTTOPRIGHT;
      return HTTOP;
    }
  }
  if (::PtInRect(&max_, p)) return HTMAXBUTTON;
  for (const RECT& r : drag_) {
    if (::PtInRect(&r, p)) return HTCAPTION;
  }
  return HTCLIENT;
}

std::optional<LRESULT> TitleBar::HandleMessage(UINT message, WPARAM wparam,
                                               LPARAM lparam) {
  switch (message) {
    case WM_SIZE:
      if (wparam != SIZE_MINIMIZED) {
        const bool maximized = wparam == SIZE_MAXIMIZED;
        if (maximized != maximized_) {
          maximized_ = maximized;
          SendState();
        }
      }
      return std::nullopt;
    case WM_NCACTIVATE:
      if ((wparam != FALSE) != foreground_) {
        foreground_ = wparam != FALSE;
        SendState();
      }
      return std::nullopt;
    case WM_STYLECHANGED:
      // Full-screen video came or went.
      if (static_cast<int>(wparam) == GWL_STYLE) SendState();
      return std::nullopt;
  }

  if (!Active()) return std::nullopt;

  switch (message) {
    case WM_NCCALCSIZE:
      if (wparam == FALSE) return std::nullopt;
      return CalcSize(wparam, lparam);

    case WM_NCHITTEST: {
      const LRESULT ours = HitTest(lparam);
      if (ours != HTCLIENT) return ours;
      const LRESULT theirs =
          ::DefWindowProc(frame_, WM_NCHITTEST, wparam, lparam);
      // Windows still knows where its own caption and buttons would be.
      switch (theirs) {
        case HTCAPTION:
        case HTSYSMENU:
        case HTMINBUTTON:
        case HTMAXBUTTON:
        case HTCLOSE:
          return HTCLIENT;
        default:
          return theirs;
      }
    }

    // Answering HTMAXBUTTON is what brings up Snap Layouts, and also means
    // Flutter never sees the pointer there. Tell it what to draw.
    case WM_NCMOUSEMOVE:
      if (wparam == HTMAXBUTTON) {
        TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE | TME_NONCLIENT, frame_,
                              0};
        ::TrackMouseEvent(&track);
        if (max_button_ != MaxButton::kPressed) SetMaxButton(MaxButton::kHover);
      } else {
        SetMaxButton(MaxButton::kNormal);
      }
      return std::nullopt;
    case WM_NCMOUSELEAVE:
      SetMaxButton(MaxButton::kNormal);
      return std::nullopt;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (wparam != HTMAXBUTTON) return std::nullopt;
      SetMaxButton(MaxButton::kPressed);
      return 0;
    case WM_NCLBUTTONUP:
      if (wparam != HTMAXBUTTON) return std::nullopt;
      if (max_button_ == MaxButton::kPressed) {
        SetMaxButton(MaxButton::kNormal);
        ToggleMaximize();
      }
      return 0;

    case WM_NCRBUTTONDOWN:
      if (wparam == HTCAPTION || wparam == HTMAXBUTTON) return 0;
      return std::nullopt;
    case WM_NCRBUTTONUP:
      if (wparam != HTCAPTION && wparam != HTMAXBUTTON) return std::nullopt;
      ShowSystemMenu(lparam);
      return 0;
  }
  return std::nullopt;
}

void TitleBar::SetEnabled(bool enabled) {
  if (enabled == enabled_) return;
  enabled_ = enabled;
  // The window may have been activated before there was anyone to notice.
  foreground_ = ::GetForegroundWindow() == frame_;
  maximized_ = ::IsZoomed(frame_) != FALSE;
  drag_.clear();
  max_ = {};
  max_button_ = MaxButton::kNormal;
  // Makes Windows ask for the client area (WM_NCCALCSIZE) again.
  ::SetWindowPos(frame_, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                     SWP_NOOWNERZORDER | SWP_NOACTIVATE);
  ApplyGlass();
}

void TitleBar::ApplyGlass() {
  // Until the caption was taken away once, what flutter_acrylic did stays as it
  // is.
  if (!glass_ || (!enabled_ && !glass_moved_)) return;
  // A Mica or acrylic window is all frame (-1), and Windows then also draws its
  // own caption buttons at the top, which show through ours. Growing the bottom
  // border over the whole window gives the same backdrop without them.
  MARGINS margins{};
  if (enabled_) {
    margins.cyBottomHeight = 1 << 15;
  } else {
    margins.cxLeftWidth = -1;
  }
  glass_moved_ = enabled_;
  ::DwmExtendFrameIntoClientArea(frame_, &margins);
}

void TitleBar::SetMaxButton(MaxButton state) {
  if (state == max_button_) return;
  max_button_ = state;
  SendState();
}

void TitleBar::ToggleMaximize() {
  ::PostMessage(frame_, WM_SYSCOMMAND,
                ::IsZoomed(frame_) ? SC_RESTORE : SC_MAXIMIZE, 0);
}

void TitleBar::ShowSystemMenu(LPARAM screen_point) {
  HMENU menu = ::GetSystemMenu(frame_, FALSE);
  if (menu == nullptr) return;
  const bool zoomed = ::IsZoomed(frame_);
  const auto enable = [menu](UINT item, bool on) {
    ::EnableMenuItem(menu, item, MF_BYCOMMAND | (on ? MF_ENABLED : MF_GRAYED));
  };
  enable(SC_RESTORE, zoomed);
  enable(SC_MOVE, !zoomed);
  enable(SC_SIZE, !zoomed);
  enable(SC_MINIMIZE, true);
  enable(SC_MAXIMIZE, !zoomed);
  enable(SC_CLOSE, true);
  ::SetMenuDefaultItem(menu, zoomed ? SC_RESTORE : SC_MAXIMIZE, FALSE);
  const UINT command = ::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, GET_X_LPARAM(screen_point),
      GET_Y_LPARAM(screen_point), 0, frame_, nullptr);
  if (command != 0) ::PostMessage(frame_, WM_SYSCOMMAND, command, 0);
}

flutter::EncodableValue TitleBar::State() const {
  const char* max = max_button_ == MaxButton::kPressed ? "pressed"
                    : max_button_ == MaxButton::kHover ? "hover"
                                                       : "normal";
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("enabled"), flutter::EncodableValue(enabled_)},
      {flutter::EncodableValue("fullScreen"),
       flutter::EncodableValue(enabled_ && !Active())},
      {flutter::EncodableValue("maximized"),
       flutter::EncodableValue(maximized_)},
      {flutter::EncodableValue("active"), flutter::EncodableValue(foreground_)},
      {flutter::EncodableValue("maxButton"),
       flutter::EncodableValue(std::string(max))},
  });
}

void TitleBar::SendState() {
  if (!enabled_) return;
  channel_->InvokeMethod("titleBarState",
                         std::make_unique<flutter::EncodableValue>(State()));
}

bool TitleBar::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    flutter::MethodResult<flutter::EncodableValue>& result) {
  const std::string& method = call.method_name();
  if (method == "setTitleBar") {
    const auto* on = std::get_if<bool>(call.arguments());
    if (on == nullptr) {
      result.Error("bad-args", "setTitleBar takes a bool");
      return true;
    }
    SetEnabled(*on);
    result.Success(State());
  } else if (method == "setTitleBarGlass") {
    const auto* on = std::get_if<bool>(call.arguments());
    if (on == nullptr) {
      result.Error("bad-args", "setTitleBarGlass takes a bool");
      return true;
    }
    glass_ = *on;
    ApplyGlass();
    result.Success();
  } else if (method == "setTitleBarRegions") {
    const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
    if (map == nullptr) {
      result.Error("bad-args", "setTitleBarRegions takes a map");
      return true;
    }
    drag_ = ReadRects(*map, "drag");
    const std::vector<RECT> max = ReadRects(*map, "max");
    max_ = max.empty() ? RECT{} : max.front();
    result.Success();
  } else if (method == "minimize") {
    ::PostMessage(frame_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
    result.Success();
  } else if (method == "toggleMaximize") {
    ToggleMaximize();
    result.Success();
  } else if (method == "close") {
    // The same path as the system menu, so WM_CLOSE reaches Dart as the exit
    // request it already answers.
    ::PostMessage(frame_, WM_SYSCOMMAND, SC_CLOSE, 0);
    result.Success();
  } else {
    return false;
  }
  return true;
}
