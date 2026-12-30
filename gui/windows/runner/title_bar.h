// From jejezz/application-release-templates common/ (conventions/title-bar.md)
#ifndef RUNNER_TITLE_BAR_H_
#define RUNNER_TITLE_BAR_H_

#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>

// Paints the title bar Windows draws in the color of the app bar below it.
// The colors come from lib/window/title_bar_style.dart.
class TitleBar {
 public:
  TitleBar(flutter::BinaryMessenger* messenger, HWND hwnd);

  // Call first in FlutterWindow::MessageHandler: plugins may consume the
  // messages this needs.
  void HandleMessage(UINT message, WPARAM wparam);

 private:
  struct Colors {
    COLORREF caption;
    COLORREF active_text;
    COLORREF inactive_text;
    COLORREF border;
  };

  void Apply(bool active);

  HWND hwnd_;
  std::optional<Colors> colors_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TITLE_BAR_H_
