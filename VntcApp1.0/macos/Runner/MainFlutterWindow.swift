import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // 界面使用登录用户权限，保留原生关闭、最小化与缩放按钮。
    self.styleMask = [
      .titled,           // 标题栏
      .closable,         // 可关闭（红色按钮）
      .miniaturizable,
      .resizable         // 可调整大小（允许拖拽边框调整窗口大小）
    ]

    // 设置最小尺寸
    self.minSize = NSSize(width: 800, height: 600)

    // 设置窗口的初始位置和大小
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  // 确保窗口可以成为主窗口
  override var canBecomeMain: Bool {
    return true
  }

  // 确保窗口可以成为关键窗口
  override var canBecomeKey: Bool {
    return true
  }

  // 允许窗口接受鼠标事件
  override var acceptsFirstResponder: Bool {
    return true
  }
}
