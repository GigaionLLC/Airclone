#ifndef RUNNER_TITLE_BAR_H_
#define RUNNER_TITLE_BAR_H_

#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <optional>
#include <vector>

// Lets Flutter draw the title bar while Windows keeps everything else about the
// frame: resize borders, shadow, rounded corners, snapping, the system menu and
// the Snap Layouts flyout.
//
// Off until Dart asks for it, and it can be turned off again while running.
// Until then every message is left alone, so a layout that wants the ordinary
// Windows title bar is not affected.
//
// Part of the channel "airclone/window" (lib/src/state/desktop_window.dart):
//   Dart -> here: setTitleBar(bool) -> state, setTitleBarRegions({drag, max}),
//                 setTitleBarGlass(bool) after every flutter_acrylic setEffect,
//                 minimize, toggleMaximize, close
//   here -> Dart: titleBarState({enabled, fullScreen, maximized, active,
//                 maxButton})
// Regions are in physical pixels relative to the Flutter view, which fills the
// client area. `drag` is a flat list of l,t,r,b quadruples; `max` is one.
class TitleBar {
 public:
  // |channel| is only used to report the state, and must outlive this.
  TitleBar(HWND frame, HWND view,
           flutter::MethodChannel<flutter::EncodableValue>* channel);
  ~TitleBar();

  TitleBar(const TitleBar&) = delete;
  TitleBar& operator=(const TitleBar&) = delete;

  // First look at every message of the top-level window. A value means the
  // message is dealt with; nullopt means carry on as before.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

  // Answers the calls above. False for any other, with |result| untouched.
  bool HandleCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                  flutter::MethodResult<flutter::EncodableValue>& result);

 private:
  enum class MaxButton { kNormal, kHover, kPressed };

  // The Flutter view covers the whole client area and is asked first. It steps
  // aside (HTTRANSPARENT) wherever HitTest() has another answer than HTCLIENT.
  static LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wparam,
                                   LPARAM lparam, UINT_PTR id, DWORD_PTR self);

  // Enabled, and the window still has a caption. Full-screen video removes the
  // caption style; there must be no drag area or buttons then.
  bool Active() const;
  LRESULT HitTest(LPARAM screen_point) const;
  LRESULT CalcSize(WPARAM wparam, LPARAM lparam) const;
  int FrameThickness() const;
  void SetEnabled(bool enabled);
  void ApplyGlass();
  void SetMaxButton(MaxButton state);
  void ShowSystemMenu(LPARAM screen_point);
  void ToggleMaximize();
  flutter::EncodableValue State() const;
  void SendState();

  HWND frame_;
  HWND view_;
  flutter::MethodChannel<flutter::EncodableValue>* channel_;
  bool enabled_ = false;
  bool glass_ = false;
  bool glass_moved_ = false;
  bool foreground_ = false;
  bool maximized_ = false;
  MaxButton max_button_ = MaxButton::kNormal;
  std::vector<RECT> drag_;
  RECT max_{};
};

#endif  // RUNNER_TITLE_BAR_H_
