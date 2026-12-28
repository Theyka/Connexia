#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <array>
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
  // Low-level keyboard hook, active only while a remote desktop has the
  // keyboard locked and this window is in the foreground.
  static LRESULT CALLBACK KeyboardHookProc(int code, WPARAM wparam,
                                           LPARAM lparam);

  void RegisterKeyboardChannel();

  // Installs or removes the hook to match |keyboard_locked_|.
  void UpdateKeyboardHook(bool window_active);

  // Returns true if the key must be kept from the system.
  bool CaptureKey(const KBDLLHOOKSTRUCT& key, bool down);

  void SendSystemKey(DWORD key, bool down);

  // The window that owns the hook. Hook procedures have no user data.
  static FlutterWindow* hook_owner_;

  HHOOK keyboard_hook_ = nullptr;
  bool keyboard_locked_ = false;

  // Keys that were kept from the system and are still held down.
  std::array<bool, 256> captured_keys_{};

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      keyboard_channel_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
