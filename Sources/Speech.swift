import AVFoundation
import Foundation
import Metal
import ScreenCaptureKit

struct Issue: LocalizedError {
  let message: String
  init(_ s: String) { message = s }
  var errorDescription: String? { message }
}

final class Recognizer {
  static let backends: Void = {
    if let folder = Bundle.main.privateFrameworksURL,
       FileManager.default.fileExists(atPath: folder.appendingPathComponent("libggml.0.dylib").path) {
      folder.path.withCString { ggml_backend_load_all_from_path($0) }
    } else {
      ggml_backend_load_all()
    }
  }()
  // Keep the native handles available even when an audio callback still owns a
  // Listener at quit. Reads can run concurrently across independent inputs.
  private static let lifetime = DispatchQueue(label: "relay.whisper.lifetime", attributes: .concurrent)
  private static var contexts = [UUID: OpaquePointer]()
  private static var terminating = false
  private let id = UUID()
  let lang: String
  init(_ url: URL, _ lang: String) throws {
    self.lang = lang
    let key = id
    try Self.lifetime.sync(flags: .barrier) {
      guard !Self.terminating else { throw Issue("Relay is closing.") }
      _ = Self.backends
      var config = whisper_context_default_params()
      config.use_gpu = MTLCreateSystemDefaultDevice() != nil
      guard let c = whisper_init_from_file_with_params(url.path, config) else {
        throw Issue("Cannot load Whisper model. Check the model file.")
      }
      Self.contexts[key] = c
    }
  }
  deinit {
    let key = id
    Self.lifetime.sync(flags: .barrier) {
      if let ctx = Self.contexts.removeValue(forKey: key) { whisper_free(ctx) }
    }
  }
  static func shutdown() {
    lifetime.sync(flags: .barrier) {
      terminating = true
      for ctx in contexts.values { whisper_free(ctx) }
      contexts.removeAll()
    }
  }
  func decode(_ samples: [Float]) throws -> String {
    try Self.lifetime.sync {
      guard let ctx = Self.contexts[id] else { throw Issue("Speech recognition has stopped.") }
      return try decode(samples, using: ctx)
    }
  }
  private func decode(_ samples: [Float], using ctx: OpaquePointer) throws -> String {
    var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
    p.n_threads = 5
    p.greedy.best_of = 1
    p.print_progress = false
    p.print_realtime = false
    p.print_timestamps = false
    p.no_context = true
    p.no_timestamps = true
    p.temperature_inc = 0
    let status = lang.withCString { ptr in
      p.language = ptr
      return whisper_full(ctx, p, samples, Int32(samples.count))
    }
    guard status == 0 else { throw Issue("Whisper failed to process audio.") }
    var result = ""
    for i in 0..<whisper_full_n_segments(ctx)
    where whisper_full_get_segment_no_speech_prob(ctx, i) < 0.7 {
      result += String(cString: whisper_full_get_segment_text(ctx, i))
    }
    if result.contains("[BLANK_AUDIO]") { return "" }
    return result.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

struct Stitcher {
  private var last = [String]()
  mutating func clean(_ text: String, final: Bool, overlap: Bool) -> String {
    let words = text.split(whereSeparator: { $0.isWhitespace })
    let normalized = words.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
    var skip = 0
    if overlap {
      for n in stride(from: min(last.count, words.count), through: 1, by: -1) {
        if last.suffix(n).elementsEqual(normalized.prefix(n)) {
          skip = n
          break
        }
      }
    }
    if final { last = Array(normalized.suffix(5)) }
    return words.dropFirst(skip).joined(separator: " ")
  }
}
final class Segmenter {
  private var pending = [Float](), quiet = 0, voiced = 0
  private var previewed = false, overlap = false
  var fast = true
  private(set) var cursor = 0
  // A preview and its correction share the same audio origin. Prefer ending
  // on a short gap over cutting a word at the maximum window length.
  func push(_ frames: [Float], _ send: ([Float], Bool, Bool) -> Void) {
    for offset in stride(from: 0, to: frames.count, by: 320) {
      let block = frames[offset..<min(offset + 320, frames.count)]
      let power = block.reduce(Float(0)) { $0 + $1 * $1 } / Float(block.count)
      cursor += block.count
      pending += block
      if power > 0.000009 {
        quiet = 0
        voiced += block.count
      } else {
        quiet += block.count
      }
      if voiced == 0 {
        if quiet > 4000 { overlap = false }
        if !overlap && pending.count > 3200 { pending.removeFirst(pending.count - 3200) }
        continue
      }
      let gap = fast ? (pending.count >= 40000 ? 1920 : 4160) : 7200
      if quiet >= gap || pending.count >= (fast ? 57600 : 128000) {
        if voiced > (overlap ? 4800 : 2600) { send(pending, true, overlap) }
        overlap = fast && quiet < gap
        pending = overlap ? Array(pending.suffix(9600)) : []
        voiced = 0
        quiet = 0
        previewed = false
      } else if fast && !previewed && pending.count >= 22400 && voiced >= 6400 && quiet == 0 {
        previewed = true
        send(pending, false, overlap)
      }
    }
  }
}

final class Listener: NSObject, SCStreamOutput, SCStreamDelegate {
  var stream: SCStream?
  let engine = AVAudioEngine()
  let audio = DispatchQueue(label: "relay.input"),
    work = DispatchQueue(label: "relay.decode", qos: .userInitiated)
  let split = Segmenter()
  private var stitch = Stitcher()
  var event: ((String, Bool, Int, Int) -> Void)?
  var correction: ((Int, Int) -> Void)?
  var sorter: SortformerEngine?
  var threshold: Float = 0.5
  private var liveAudio = [Float]()
  private var lastSpeaker = 0
  private var waiting = [(start: Int, end: Int, initial: Int)]()
  private var stopped = false
  private func aiPush(_ audio: [Float]) {
    guard !stopped, let sorter else { return }
    do {
      try sorter.push(audio)
      while let first = waiting.first, first.end <= sorter.timeline.end * 1280 {
        waiting.removeFirst()
        let speaker = sorter.timeline.speaker(
          first.start, first.end, previous: first.initial, threshold: threshold)
        lastSpeaker = speaker
        correction?(first.end, speaker)
      }
    } catch {
      stopped = true
      output("Sortformer: " + error.localizedDescription, true)
    }
  }
  var detect = false
  private var voices = VoiceTracker()
  private let voiceQueue = DispatchQueue(label: "relay.speakers", qos: .userInitiated)
  private final class Match: @unchecked Sendable { var number = 0 }
  let recognizer: Recognizer
  let output: (String, Bool) -> Void
  var converter: AVAudioConverter?
  let target = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
  init(_ r: Recognizer, _ output: @escaping (String, Bool) -> Void) {
    recognizer = r
    self.output = output
  }
  func start(_ source: String) async throws {
    if source == "Microphone" {
      guard await AVCaptureDevice.requestAccess(for: .audio) else {
        throw Issue("Allow microphone access in System Settings.")
      }
      let node = engine.inputNode
      let format = node.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        throw Issue("No microphone available.")
      }
      node.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] b, _ in
        self?.consume(b)
      }
      try engine.start()
      return
    }
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: false)
    guard let display = content.displays.first else { throw Issue("No active display.") }
    let filter: SCContentFilter
    if source == "Mac audio" {
      filter = SCContentFilter(display: display, excludingWindows: [])
    } else {
      let apps = content.applications.filter { $0.applicationName == source }
      guard !apps.isEmpty else { throw Issue("Open the selected app first.") }
      filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
    }
    let c = SCStreamConfiguration()
    c.capturesAudio = true
    c.excludesCurrentProcessAudio = true
    c.sampleRate = 48000
    c.channelCount = 1
    c.width = 2
    c.height = 2
    c.minimumFrameInterval = CMTime(value: 1, timescale: 1)
    let s = SCStream(filter: filter, configuration: c, delegate: self)
    try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: audio)
    stream = s
    try await s.startCapture()
  }
  func stop() {
    if engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    stream?.stopCapture(completionHandler: nil)
    stream = nil
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    output(error.localizedDescription, true)
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard type == .audio, b.isValid, let d = b.formatDescription,
      let a = CMAudioFormatDescriptionGetStreamBasicDescription(d),
      let f = AVAudioFormat(streamDescription: a), b.numSamples > 0,
      let pcm = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(b.numSamples))
    else { return }
    pcm.frameLength = pcm.frameCapacity
    if CMSampleBufferCopyPCMDataIntoAudioBufferList(
      b, at: 0, frameCount: Int32(b.numSamples), into: pcm.mutableAudioBufferList) == 0
    {
      consume(pcm)
    }
  }
  func consume(_ b: AVAudioPCMBuffer) {
    if converter?.inputFormat != b.format {
      converter = AVAudioConverter(from: b.format, to: target)
    }
    guard
      let dest = AVAudioPCMBuffer(
        pcmFormat: target,
        frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16000 / b.format.sampleRate) + 64),
      let converter
    else { return }
    var given = false
    var err: NSError?
    converter.convert(to: dest, error: &err) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return b
    }
    if let err {
      output(err.localizedDescription, true)
      return
    }
    guard let channel = dest.floatChannelData?[0] else { return }
    let frames = Array(UnsafeBufferPointer(start: channel, count: Int(dest.frameLength)))
    if sorter != nil {
      liveAudio += frames
      if liveAudio.count >= 2560 {
        let buffered = liveAudio
        liveAudio = []
        voiceQueue.async { [weak self] in self?.aiPush(buffered) }
      }
    }
    split.push(frames) {
      samples, final, overlap in
      let end = split.cursor
      let begin = end - samples.count + (overlap ? 9600 : 0)
      let match = Match()
      let done = DispatchGroup()
      if detect {
        done.enter()
        voiceQueue.async { [weak self] in
          defer { done.leave() }
          let clip = overlap ? Array(samples.dropFirst(9600)) : samples
          match.number = self?.voices.classify(clip, commit: final) ?? 0
        }
      }
      work.async { [weak self] in
        guard let self else { return }
        do {
          let t = self.stitch.clean(
            try self.recognizer.decode(samples), final: final, overlap: overlap)
          if let event = self.event {
            done.wait()
            if let sorter = self.sorter {
              self.voiceQueue.async { [weak self] in
                guard let self else { return }
                let speaker = sorter.timeline.speaker(
                  begin, end, previous: self.lastSpeaker, threshold: self.threshold)
                event(t, final, speaker, end)
                if final {
                  self.lastSpeaker = speaker
                  if end > sorter.timeline.end * 1280 { self.waiting.append((begin, end, speaker)) }
                }
              }
            } else {
              event(t, final, match.number, end)
            }
          } else if final {
            self.output(t, false)
          }
        } catch { self.output(error.localizedDescription, true) }
      }
    }
  }
}
