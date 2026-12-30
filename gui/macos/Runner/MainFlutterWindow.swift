import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var titleBarStyle: TitleBarStyle?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController

    // Size, minimum size and title are set from Dart with window_manager
    // (lib/main.dart), the same on every platform.
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    titleBarStyle = TitleBarStyle(window: self, controller: flutterViewController)

    super.awakeFromNib()
  }
}

// From jejezz/application-release-templates common/ (conventions/title-bar.md)

/// 제목 표시줄을 바로 아래 앱 바와 같은 색으로 잇는다. 투명하게 하면 그 자리에 창 배경색이 보인다.
/// 내용 영역은 Flutter가 덮으므로 배경색은 제목 표시줄에만 보인다. 글자·신호등 단추는 OS가
/// 창의 밝기(`windowManager.setBrightness`)에 맞춰 그리고 창 테두리도 OS가 그린다. 색은 lib/window/title_bar_style.dart가 보낸다.
final class TitleBarStyle {
  private weak var window: NSWindow?
  private var background: NSColor?
  private var hideTitle = false
  private var observers: [NSObjectProtocol] = []

  init(window: NSWindow, controller: FlutterViewController) {
    self.window = window
    let channel = FlutterMethodChannel(
      name: "app/title_bar", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setStyle" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [Any], args.count == 5,
        let argb = (args[0] as? NSNumber)?.int64Value, let hide = args[4] as? Bool
      else {
        result(FlutterError(
          code: "bad-args",
          message: "setStyle expects [caption, activeText, inactiveText, border, hideTitle]",
          details: nil))
        return
      }
      self?.background = NSColor(
        srgbRed: CGFloat((argb >> 16) & 0xFF) / 255, green: CGFloat((argb >> 8) & 0xFF) / 255,
        blue: CGFloat(argb & 0xFF) / 255, alpha: 1)
      self?.hideTitle = hide
      self?.apply(fullScreen: self?.window?.styleMask.contains(.fullScreen) ?? false)
      result(nil)
    }
    // 전체 화면에서는 메뉴 막대와 함께 내려오는 제목 표시줄이 내용 위에 겹치므로 투명을 끈다.
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
      ) { [weak self] _ in self?.apply(fullScreen: true) },
      center.addObserver(
        forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main
      ) { [weak self] _ in self?.apply(fullScreen: false) },
    ]
  }

  deinit { observers.forEach(NotificationCenter.default.removeObserver) }

  private func apply(fullScreen: Bool) {
    guard let window, let background else { return }
    window.backgroundColor = background
    window.titlebarAppearsTransparent = !fullScreen
    window.titleVisibility = hideTitle && !fullScreen ? .hidden : .visible
  }
}
