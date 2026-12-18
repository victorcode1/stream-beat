import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// "¿Que suena?" con ShazamKit; el codigo es el mismo que en iOS.
  private var songRecognitionChannel: SongRecognitionChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // Tamano de escritorio al abrir; el minimo mantiene usable el diseno movil.
    self.setContentSize(NSSize(width: 1200, height: 800))
    self.contentMinSize = NSSize(width: 400, height: 640)
    self.center()
    self.setFrameAutosaveName("StreamBeatMainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)
    songRecognitionChannel = SongRecognitionChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
    if let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String {
      self.title = appName
    }
  }
}
