#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "title_bar.h"
#include "win32_window.h"

// The registered message a second launch broadcasts to ask the running
// Airclone to show its window (single instance, #54). Carries no data.
UINT AircloneShowWindowMessage();

// The sign-in launch flag. A launch with it starts hidden in the tray.
inline constexpr char kTrayLaunchFlag[] = "--tray";

// Started by another program that wants to ask Airclone something: hidden, but
// not for the tray. Dart side: lib/src/assistant/host.dart.
inline constexpr char kAssistantHostFlag[] = "--assistant-host";

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // `--tray` (#54): never show the window on the first frame; it stays hidden
  // until Dart (the tray's "Open Airclone") or a second launch shows it.
  // Only a launch for the tray tells Dart so.
  void SetStartHidden(bool hidden, bool assistant_host) {
    start_hidden_ = hidden;
    assistant_host_ = assistant_host;
  }

  // Brings the window back and to the front: from the tray, or because a
  // second launch asked this one to.
  void ShowAndFocus();

  // Shows a hidden window small, for a question. This is not opening Airclone,
  // so nobody who waits for that hears of it. False when it cannot be shown.
  bool ShowQuestion();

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

  // 'airclone/window' (#54): hide/show, start-hidden, the sign-in launch, and
  // the title bar.
  // Dart side: lib/src/state/desktop_window.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // Tabs in the title bar, while Dart asks for it. Reports through
  // |window_channel_|.
  std::unique_ptr<TitleBar> title_bar_;

  bool start_hidden_ = false;
  bool assistant_host_ = false;
  // Whether the hidden window was ever shown, and who waits to hear of it.
  bool shown_ = false;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> until_shown_;
  // The window has the small size of a question, until it is really opened, and
  // then it is again as in |placement_|.
  bool small_ = false;
  WINDOWPLACEMENT placement_ = {sizeof(WINDOWPLACEMENT)};

  bool minimize_to_tray_ = false;
  // Windows is logging off, or an installer is closing apps.
  bool session_ending_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
