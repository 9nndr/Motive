import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // AbsentMotion's desk window: 90% of the screen, never under 820x560.
    let screen = self.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let windowFrame = screen.insetBy(dx: screen.width * 0.05, dy: screen.height * 0.05)
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 820, height: 560)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
    // The nib's 800x600 content size wins over a frame set while it loads.
    DispatchQueue.main.async {
      self.setFrame(windowFrame, display: true)
      self.center()
    }
  }
}
