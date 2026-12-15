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
  static let backends: Void = ggml_backend_load_all()
  let ctx: OpaquePointer
  let lang: String
  init(_ url: URL, _ lang: String) throws {
    self.lang = lang
    _ = Self.backends
    var config = whisper_context_default_params()
    config.use_gpu = MTLCreateSystemDefaultDevice() != nil
    guard let c = whisper_init_from_file_with_params(url.path, config) else {
      throw Issue("Cannot load Whisper model. Check the model file.")
    }
    ctx = c
  }
  deinit { whisper_free(ctx) }
  func decode(_ samples: [Float]) throws -> String {
    var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
    p.n_threads = 5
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
    return result.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

final class Segmenter {
  var pending = [Float](), quiet = 0, voiced = 0
  func push(_ frames: [Float], _ send: ([Float]) -> Void) {
    let power = frames.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, frames.count))
    pending += frames
    if power > 0.000009 {
      quiet = 0
      voiced += frames.count
    } else {
      quiet += frames.count
    }
    if voiced == 0 {
      pending = Array(pending.suffix(3200))
      return
    }
    if quiet >= 8800 || pending.count >= 160000 {
      if voiced > 2600 { send(pending) }
      pending = []
      voiced = 0
      quiet = 0
    }
  }
}

final class Listener: NSObject, SCStreamOutput, SCStreamDelegate {
  var stream: SCStream?
  let engine = AVAudioEngine()
  let audio = DispatchQueue(label: "relay.input"), work = DispatchQueue(label: "relay.decode")
  let split = Segmenter()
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
    split.push(Array(UnsafeBufferPointer(start: channel, count: Int(dest.frameLength)))) {
      samples in
      work.async { [weak self] in
        guard let self else { return }
        do {
          let t = try self.recognizer.decode(samples)
          if !t.isEmpty { self.output(t, false) }
        } catch { self.output(error.localizedDescription, true) }
      }
    }
  }
}
