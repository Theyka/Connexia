#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Posted by the keyboard hook to its own window. The hook has to return
// quickly, or Windows stops calling it.
constexpr UINT kSystemKeyMessage = WM_APP + 0x51;

bool IsDown(int key) { return (::GetAsyncKeyState(key) & 0x8000) != 0; }

// Whether Windows itself would act on this key press.
bool IsSystemShortcut(const KBDLLHOOKSTRUCT& key) {
  const bool alt = (key.flags & LLKHF_ALTDOWN) != 0;
  switch (key.vkCode) {
    case VK_LWIN:
    case VK_RWIN:
      return true;
    case VK_TAB:
    case VK_F4:
      return alt;
    case VK_ESCAPE:
      // Alt+Esc, Ctrl+Esc and Ctrl+Shift+Esc.
      return alt || IsDown(VK_CONTROL);
    default:
      return false;
  }
}

}  // namespace

FlutterWindow* FlutterWindow::hook_owner_ = nullptr;

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  keyboard_locked_ = false;
  UpdateKeyboardHook(false);
}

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
  RegisterKeyboardChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  return true;
}

void FlutterWindow::RegisterKeyboardChannel() {
  keyboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "connexia/keyboard",
          &flutter::StandardMethodCodec::GetInstance());
  keyboard_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setLocked") {
          result->NotImplemented();
          return;
        }
        const auto* locked = call.arguments() == nullptr
                                 ? nullptr
                                 : std::get_if<bool>(call.arguments());
        keyboard_locked_ = locked != nullptr && *locked;
        UpdateKeyboardHook(::GetForegroundWindow() == GetHandle());
        result->Success();
      });
}

void FlutterWindow::UpdateKeyboardHook(bool window_active) {
  const bool install = keyboard_locked_ && window_active;
  if (install == (keyboard_hook_ != nullptr)) {
    return;
  }
  if (install) {
    hook_owner_ = this;
    keyboard_hook_ = ::SetWindowsHookExW(WH_KEYBOARD_LL, KeyboardHookProc,
                                         ::GetModuleHandleW(nullptr), 0);
    return;
  }
  ::UnhookWindowsHookEx(keyboard_hook_);
  keyboard_hook_ = nullptr;
  hook_owner_ = nullptr;
  // Their release will no longer be seen, so release them on the remote now.
  // Posted like the presses, which may still be waiting in the queue.
  for (DWORD key = 0; key < captured_keys_.size(); ++key) {
    if (captured_keys_[key]) {
      captured_keys_[key] = false;
      if (GetHandle() != nullptr) {
        ::PostMessageW(GetHandle(), kSystemKeyMessage, key, 0);
      }
    }
  }
}

LRESULT CALLBACK FlutterWindow::KeyboardHookProc(int code, WPARAM wparam,
                                                 LPARAM lparam) {
  if (code == HC_ACTION && hook_owner_ != nullptr) {
    const auto& key = *reinterpret_cast<const KBDLLHOOKSTRUCT*>(lparam);
    const bool down = wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN;
    if (hook_owner_->CaptureKey(key, down)) {
      return 1;
    }
  }
  return ::CallNextHookEx(nullptr, code, wparam, lparam);
}

bool FlutterWindow::CaptureKey(const KBDLLHOOKSTRUCT& key, bool down) {
  if (key.vkCode >= captured_keys_.size()) {
    return false;
  }
  bool& captured = captured_keys_[key.vkCode];
  if (down) {
    if (!captured) {
      // A key that was already down before the hook was installed must stay
      // with the system, or it would never see the release.
      if (!IsSystemShortcut(key) || IsDown(static_cast<int>(key.vkCode)) ||
          ::GetForegroundWindow() != GetHandle()) {
        return false;
      }
      captured = true;
    }
  } else {
    if (!captured) {
      return false;
    }
    captured = false;
  }
  ::PostMessageW(GetHandle(), kSystemKeyMessage, key.vkCode, down ? 1 : 0);
  return true;
}

void FlutterWindow::SendSystemKey(DWORD key, bool down) {
  if (!keyboard_channel_) {
    return;
  }
  keyboard_channel_->InvokeMethod(
      "systemKey",
      std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
          {flutter::EncodableValue("key"),
           flutter::EncodableValue(static_cast<int32_t>(key))},
          {flutter::EncodableValue("down"), flutter::EncodableValue(down)},
      }));
}

void FlutterWindow::OnDestroy() {
  keyboard_locked_ = false;
  UpdateKeyboardHook(false);
  keyboard_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before the plugins, which may consume the message.
  if (message == WM_ACTIVATE) {
    UpdateKeyboardHook(LOWORD(wparam) != WA_INACTIVE);
  } else if (message == kSystemKeyMessage) {
    SendSystemKey(static_cast<DWORD>(wparam), lparam != 0);
    return 0;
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
