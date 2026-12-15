import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // Tamano de escritorio al abrir; el minimo mantiene usable el diseno movil.
    self.setContentSize(NSSize(width: 1200, height: 800))
    self.contentMinSize = NSSize(width: 400, height: 640)
    self.center()
    self.setFrameAutosaveName("StreamBeatMainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)

    self.title = "StreamBeat"

    super.awakeFromNib()
  }
}
