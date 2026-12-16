import AVFAudio
import ShazamKit

#if os(iOS)
import Flutter
#else
import AVFoundation
import FlutterMacOS
#endif

/// Reconoce canciones con ShazamKit y lee el titulo que mandan las emisoras.
///
/// Metodos del canal `streambeat/song_recognition`:
/// - `readStationTitle(url)`: el `StreamTitle` ICY de la emisora, o `nil`.
/// - `recognizeStream(url, seconds)`: toma unos segundos de la señal y los
///   reconoce. No usa el microfono, asi funciona con audifonos.
/// - `recognizeMicrophone(seconds)`: escucha lo que suena alrededor.
/// - `cancel`: detiene el reconocimiento en curso.
///
/// El mismo archivo se compila en iOS y en macOS (desde `macos/Runner`).
final class SongRecognitionChannel {
  private let channel: FlutterMethodChannel
  private var task: RecognitionTask?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "streambeat/song_recognition",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let seconds = (args["seconds"] as? NSNumber)?.doubleValue ?? 12
    switch call.method {
    case "readStationTitle":
      guard let url = Self.url(args) else { return result(Self.badUrl) }
      start(StationTitleTask(url: url), result: result)
    case "recognizeStream":
      guard let url = Self.url(args) else { return result(Self.badUrl) }
      start(StreamMatchTask(url: url, seconds: seconds), result: result)
    case "recognizeMicrophone":
      start(MicrophoneMatchTask(seconds: seconds), result: result)
    case "cancel":
      task?.cancel()
      task = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Solo hay un reconocimiento a la vez: uno nuevo cancela el anterior.
  private func start(_ next: RecognitionTask, result: @escaping FlutterResult) {
    task?.cancel()
    task = next
    next.run { [weak self, weak next] value in
      DispatchQueue.main.async {
        if let next, self?.task === next { self?.task = nil }
        result(value)
      }
    }
  }

  private static func url(_ args: [String: Any]) -> URL? {
    guard let raw = args["url"] as? String else { return nil }
    return URL(string: raw)
  }

  private static let badUrl = FlutterError(
    code: "bad_url", message: "Missing or invalid stream URL", details: nil
  )
}

// MARK: - Tareas

/// Una tarea entrega exactamente un valor: un diccionario, `nil` o un
/// `FlutterError`.
class RecognitionTask: NSObject {
  private var completion: ((Any?) -> Void)?

  func run(_ completion: @escaping (Any?) -> Void) {
    self.completion = completion
    begin()
  }

  func begin() {}

  func cancel() {
    finish(FlutterError(code: "cancelled", message: nil, details: nil))
  }

  /// Libera los recursos de la tarea; la llaman `finish` y `cancel`.
  func cleanUp() {}

  final func finish(_ value: Any?) {
    guard let completion else { return }
    self.completion = nil
    cleanUp()
    completion(value)
  }

  final func fail(_ code: String, _ message: String? = nil) {
    finish(FlutterError(code: code, message: message, details: nil))
  }
}

/// Lee el primer bloque de metadatos ICY de la emisora.
final class StationTitleTask: RecognitionTask {
  private let url: URL
  private var reader: StreamReader?

  init(url: URL) { self.url = url }

  override func begin() {
    let reader = StreamReader(url: url, wantsMetadata: true, timeout: 8)
    self.reader = reader
    reader.onTitle = { [weak self] title in self?.finish(title) }
    // Sin metadatos (o sin red) no hay titulo; el reconocimiento sigue.
    reader.onEnd = { [weak self] _, _, _ in self?.finish(nil) }
    reader.start(maxAudioBytes: 512 * 1024)
  }

  override func cleanUp() {
    reader?.stop()
    reader = nil
  }
}

/// Toma unos segundos de la señal de la emisora y los pasa a ShazamKit.
final class StreamMatchTask: RecognitionTask {
  private let url: URL
  private let seconds: Double
  private var reader: StreamReader?
  private var matcher: SignatureMatcher?

  init(url: URL, seconds: Double) {
    self.url = url
    self.seconds = seconds
  }

  override func begin() {
    let reader = StreamReader(url: url, wantsMetadata: false, timeout: seconds + 10)
    self.reader = reader
    reader.onEnd = { [weak self] audio, contentType, error in
      self?.recognize(audio: audio, contentType: contentType, error: error)
    }
    reader.start(seconds: seconds)
  }

  private func recognize(audio: Data, contentType: String?, error: Error?) {
    guard audio.count >= 16 * 1024 else {
      return fail("network", error?.localizedDescription)
    }
    guard let ext = Self.fileExtension(for: contentType) else {
      return fail("unsupported_stream", contentType)
    }
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("radio-sample-\(UUID().uuidString).\(ext)")
    do {
      try audio.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let signature = try SignatureBuilder.signature(fromFile: file, maxSeconds: seconds)
      let matcher = SignatureMatcher()
      self.matcher = matcher
      matcher.match(signature) { [weak self] value in self?.finish(value) }
    } catch {
      fail("unsupported_stream", error.localizedDescription)
    }
  }

  override func cleanUp() {
    reader?.stop()
    reader = nil
    matcher = nil
  }

  /// Formatos que AVAudioFile sabe leer desde un trozo de la señal.
  static func fileExtension(for contentType: String?) -> String? {
    let type = (contentType ?? "audio/mpeg").lowercased()
    if type.contains("mpegurl") || type.contains("ogg") || type.contains("opus") {
      return nil
    }
    if type.contains("aac") { return "aac" }
    if type.contains("mp4") || type.contains("m4a") { return "m4a" }
    return "mp3"
  }
}

/// Escucha el micrófono hasta encontrar la canción o agotar el tiempo.
final class MicrophoneMatchTask: RecognitionTask, SHSessionDelegate {
  private let seconds: Double
  private let session = SHSession()
  private let engine = AVAudioEngine()
  private var converter: PCMConverter?
  private var timer: Timer?
  private var lastError: Error?

  init(seconds: Double) { self.seconds = seconds }

  override func begin() {
    session.delegate = self
    let answer: (Bool) -> Void = { [weak self] granted in
      DispatchQueue.main.async {
        guard let self else { return }
        granted ? self.listen() : self.fail("permission_denied")
      }
    }
    #if os(iOS)
    AVAudioSession.sharedInstance().requestRecordPermission(answer)
    #else
    AVCaptureDevice.requestAccess(for: .audio, completionHandler: answer)
    #endif
  }

  private func listen() {
    do {
      #if os(iOS)
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.record, mode: .measurement)
      try audio.setActive(true)
      #endif
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      let converter = try PCMConverter(from: format)
      self.converter = converter
      input.installTap(onBus: 0, bufferSize: 4096, format: format) {
        [weak self] buffer, _ in
        guard let self, let converted = converter.convert(buffer) else { return }
        self.session.matchStreamingBuffer(converted, at: nil)
      }
      engine.prepare()
      try engine.start()
    } catch {
      return fail("microphone", error.localizedDescription)
    }
    timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) {
      [weak self] _ in
      guard let self else { return }
      if let error = self.lastError {
        self.fail("recognition_failed", error.localizedDescription)
      } else {
        self.fail("no_match")
      }
    }
  }

  func session(_ session: SHSession, didFind match: SHMatch) {
    let value = SignatureMatcher.payload(match)
    DispatchQueue.main.async { [weak self] in self?.finish(value) }
  }

  func session(
    _ session: SHSession,
    didNotFindMatchFor signature: SHSignature,
    error: Error?
  ) {
    // En modo continuo cada intento fallido llega aqui; se sigue escuchando
    // hasta que se acabe el tiempo.
    DispatchQueue.main.async { [weak self] in
      if let error { self?.lastError = error }
    }
  }

  override func cleanUp() {
    timer?.invalidate()
    timer = nil
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
    #if os(iOS)
    try? AVAudioSession.sharedInstance().setActive(
      false, options: .notifyOthersOnDeactivation
    )
    #endif
  }
}

// MARK: - ShazamKit

/// Busca una firma en el catálogo de Shazam.
final class SignatureMatcher: NSObject, SHSessionDelegate {
  private let session = SHSession()
  private var completion: ((Any?) -> Void)?

  /// Si ShazamKit rechaza la firma no llama al delegado; sin este limite la
  /// app se quedaria esperando para siempre.
  static let timeout: TimeInterval = 20

  func match(_ signature: SHSignature, completion: @escaping (Any?) -> Void) {
    self.completion = completion
    session.delegate = self
    session.match(signature)
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout) { [weak self] in
      self?.deliver(FlutterError(code: "no_match", message: "timeout", details: nil))
    }
  }

  func session(_ session: SHSession, didFind match: SHMatch) {
    deliver(Self.payload(match))
  }

  func session(
    _ session: SHSession,
    didNotFindMatchFor signature: SHSignature,
    error: Error?
  ) {
    if let error {
      deliver(FlutterError(
        code: "recognition_failed",
        message: error.localizedDescription,
        details: nil
      ))
    } else {
      deliver(FlutterError(code: "no_match", message: nil, details: nil))
    }
  }

  private func deliver(_ value: Any?) {
    DispatchQueue.main.async { [weak self] in
      let completion = self?.completion
      self?.completion = nil
      completion?(value)
    }
  }

  static func payload(_ match: SHMatch) -> Any? {
    guard let item = match.mediaItems.first else {
      return FlutterError(code: "no_match", message: nil, details: nil)
    }
    return [
      "title": item.title ?? "",
      "artist": item.artist ?? "",
      "artworkUrl": item.artworkURL?.absoluteString ?? "",
      "appleMusicUrl": item.appleMusicURL?.absoluteString ?? "",
      "isrc": item.isrc ?? "",
    ]
  }
}

/// Genera la firma de Shazam a partir de un archivo de audio.
enum SignatureBuilder {
  /// ShazamKit rechaza las firmas de mas de 12 s sin avisar al delegado; se
  /// deja margen.
  static let maxMatchSeconds = 10.0

  static func signature(fromFile url: URL, maxSeconds: Double) throws -> SHSignature {
    let file = try AVAudioFile(forReading: url)
    let converter = try PCMConverter(from: file.processingFormat)
    let generator = SHSignatureGenerator()
    let chunk: AVAudioFrameCount = 8192
    let seconds = min(maxSeconds, maxMatchSeconds)
    let maxFrames = AVAudioFramePosition(seconds * file.processingFormat.sampleRate)
    let lastFrame = min(file.length, maxFrames)
    while file.framePosition < lastFrame {
      // El ultimo trozo se corta para no pasar del limite.
      let frames = min(chunk, AVAudioFrameCount(lastFrame - file.framePosition))
      guard let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: frames
      ) else { break }
      do {
        try file.read(into: buffer, frameCount: frames)
      } catch {
        // Un trozo cortado a la mitad puede terminar en un cuadro roto.
        break
      }
      if buffer.frameLength == 0 { break }
      if let converted = converter.convert(buffer) {
        try generator.append(converted, at: nil)
      }
    }
    return generator.signature()
  }
}

/// Pasa el audio a PCM mono de 44,1 kHz, que ShazamKit acepta siempre.
final class PCMConverter {
  static let target = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 1, interleaved: false
  )!

  private let converter: AVAudioConverter

  init(from format: AVAudioFormat) throws {
    guard let converter = AVAudioConverter(from: format, to: Self.target) else {
      throw NSError(domain: "SongRecognition", code: 1)
    }
    self.converter = converter
  }

  func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    let ratio = Self.target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
    guard let output = AVAudioPCMBuffer(pcmFormat: Self.target, frameCapacity: capacity)
    else { return nil }
    var consumed = false
    var error: NSError?
    converter.convert(to: output, error: &error) { _, status in
      if consumed {
        status.pointee = .noDataNow
        return nil
      }
      consumed = true
      status.pointee = .haveData
      return buffer
    }
    return error == nil && output.frameLength > 0 ? output : nil
  }
}

// MARK: - Lectura de la señal

/// Descarga un trozo de la emisora y separa el audio de los metadatos ICY.
final class StreamReader: NSObject, URLSessionDataDelegate {
  private let url: URL
  private let wantsMetadata: Bool
  private let timeout: TimeInterval
  private var session: URLSession?
  private var timer: Timer?
  private var maxAudioBytes = 0
  private var seconds: Double?

  private var audio = Data()
  private var contentType: String?
  private var metaInterval = 0
  private var untilMeta = 0
  private var metaLength = -1
  private var meta = Data()
  private var ended = false

  var onTitle: ((String) -> Void)?
  var onEnd: ((Data, String?, Error?) -> Void)?

  init(url: URL, wantsMetadata: Bool, timeout: TimeInterval) {
    self.url = url
    self.wantsMetadata = wantsMetadata
    self.timeout = timeout
  }

  /// Lee unos [seconds] de audio, segun la tasa de bits que anuncia la emisora.
  func start(seconds: Double) {
    self.seconds = seconds
    start(maxAudioBytes: Int(seconds * 128_000 / 8))
  }

  func start(maxAudioBytes: Int) {
    self.maxAudioBytes = maxAudioBytes
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("StreamBeat", forHTTPHeaderField: "User-Agent")
    if wantsMetadata { request.setValue("1", forHTTPHeaderField: "Icy-MetaData") }
    let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
    self.session = session
    session.dataTask(with: request).resume()
    timer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) {
      [weak self] _ in self?.end(nil)
    }
  }

  func stop() {
    ended = true
    timer?.invalidate()
    timer = nil
    session?.invalidateAndCancel()
    session = nil
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    let http = response as? HTTPURLResponse
    contentType = http?.value(forHTTPHeaderField: "Content-Type")
    if wantsMetadata {
      metaInterval = Int(http?.value(forHTTPHeaderField: "icy-metaint") ?? "") ?? 0
      untilMeta = metaInterval
      // Sin metadatos ICY no hay titulo que leer.
      if metaInterval <= 0 {
        completionHandler(.cancel)
        return end(nil)
      }
    }
    if let seconds, let kbps = Self.bitrate(http) {
      maxAudioBytes = min(Int(seconds * Double(kbps) * 1000 / 8), 2 * 1024 * 1024)
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard !ended else { return }
    if metaInterval > 0 { consumeWithMetadata(data) } else { audio.append(data) }
    if !ended && audio.count >= maxAudioBytes { end(nil) }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    end(error)
  }

  private func consumeWithMetadata(_ data: Data) {
    var index = data.startIndex
    while index < data.endIndex && !ended {
      if untilMeta > 0 {
        let take = min(untilMeta, data.endIndex - index)
        audio.append(data[index..<index + take])
        untilMeta -= take
        index += take
      } else if metaLength < 0 {
        metaLength = Int(data[index]) * 16
        index += 1
        meta.removeAll()
        if metaLength == 0 { metaBlockDone() }
      } else {
        let take = min(metaLength - meta.count, data.endIndex - index)
        meta.append(data[index..<index + take])
        index += take
        if meta.count == metaLength { metaBlockDone() }
      }
    }
  }

  private func metaBlockDone() {
    metaLength = -1
    untilMeta = metaInterval
    let text = String(decoding: meta, as: UTF8.self)
    guard let title = Self.streamTitle(text) else { return }
    onTitle?(title)
  }

  private func end(_ error: Error?) {
    guard !ended else { return }
    stop()
    onEnd?(audio, contentType, error)
  }

  /// `StreamTitle='Artista - Cancion';StreamUrl='';` -> `Artista - Cancion`.
  static func streamTitle(_ metadata: String) -> String? {
    guard let start = metadata.range(of: "StreamTitle='") else { return nil }
    let rest = metadata[start.upperBound...]
    let end = rest.range(of: "';")?.lowerBound ?? rest.endIndex
    let title = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    return title.isEmpty ? nil : title
  }

  private static func bitrate(_ response: HTTPURLResponse?) -> Int? {
    guard let raw = response?.value(forHTTPHeaderField: "icy-br") else { return nil }
    let first = raw.split(separator: ",").first.map(String.init) ?? raw
    guard let kbps = Int(first.trimmingCharacters(in: .whitespaces)), kbps > 0 else {
      return nil
    }
    return kbps
  }
}
