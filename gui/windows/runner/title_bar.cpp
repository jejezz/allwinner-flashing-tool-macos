// From jejezz/application-release-templates common/ (conventions/title-bar.md)
#include "title_bar.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <uxtheme.h>

#include <variant>

// Windows 11 (build 22000) window attributes, redefined in case the Windows
// SDK is older. Windows 10 rejects them, which leaves its colors as they were.
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif
#ifndef DWMWA_COLOR_DEFAULT
#define DWMWA_COLOR_DEFAULT 0xFFFFFFFF
#endif

namespace {

// 0xAARRGGBB (Dart's Color.toARGB32) to 0x00BBGGRR.
COLORREF ToColorRef(int64_t argb) {
  return RGB((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF);
}

// Hides or shows the caption's title and icon. The window text itself stays, so
// the taskbar and Alt+Tab still name the window.
void SetTitleVisible(HWND hwnd, bool visible) {
  WTA_OPTIONS options = {};
  options.dwMask = WTNCA_NODRAWCAPTION | WTNCA_NODRAWICON;
  options.dwFlags = visible ? 0 : options.dwMask;
  SetWindowThemeAttribute(hwnd, WTA_NONCLIENT, &options, sizeof(options));
}

bool IsHighContrastOn() {
  HIGHCONTRASTW hc = {sizeof(hc)};
  return SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(hc), &hc, 0) &&
         (hc.dwFlags & HCF_HIGHCONTRASTON) != 0;
}

}  // namespace

TitleBar::TitleBar(flutter::BinaryMessenger* messenger, HWND hwnd)
    : hwnd_(hwnd),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "app/title_bar",
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "setStyle") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
    if (args == nullptr || args->size() != 5 ||
        !std::holds_alternative<bool>((*args)[4])) {
      result->Error("bad-args",
                    "setStyle expects [caption, activeText, inactiveText, "
                    "border, hideTitle]");
      return;
    }
    colors_ = Colors{
        ToColorRef((*args)[0].LongValue()),
        ToColorRef((*args)[1].LongValue()),
        ToColorRef((*args)[2].LongValue()),
        ToColorRef((*args)[3].LongValue()),
    };
    SetTitleVisible(hwnd_, !std::get<bool>((*args)[4]));
    Apply(GetActiveWindow() == hwnd_);
    result->Success();
  });
}

void TitleBar::HandleMessage(UINT message, WPARAM wparam) {
  // Windows keeps a custom color when the window loses focus, so swap it here.
  if (message == WM_NCACTIVATE) {
    Apply(wparam != 0);
  } else if (message == WM_SETTINGCHANGE && wparam == SPI_SETHIGHCONTRAST) {
    Apply(GetActiveWindow() == hwnd_);
  }
}

void TitleBar::Apply(bool active) {
  if (!colors_) {
    return;
  }
  COLORREF caption = DWMWA_COLOR_DEFAULT;
  COLORREF text = DWMWA_COLOR_DEFAULT;
  COLORREF border = DWMWA_COLOR_DEFAULT;
  // A Windows contrast theme is the user's accessibility choice; keep it.
  if (!IsHighContrastOn()) {
    caption = colors_->caption;
    text = active ? colors_->active_text : colors_->inactive_text;
    border = colors_->border;
  }
  DwmSetWindowAttribute(hwnd_, DWMWA_CAPTION_COLOR, &caption, sizeof(caption));
  DwmSetWindowAttribute(hwnd_, DWMWA_TEXT_COLOR, &text, sizeof(text));
  // Not the caption color, which hides the edge between overlapping dark
  // windows. DWM ignores alpha, so Dart sends the divider color already blended.
  DwmSetWindowAttribute(hwnd_, DWMWA_BORDER_COLOR, &border, sizeof(border));
}
