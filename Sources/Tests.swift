import AVFoundation
import Foundation

func tests() {
  do {
    for provider in Provider.allCases {
      let request = try provider.request("dummy", provider.model, "test", "hello")
      precondition(
        request.url?.absoluteString == provider.endpoint
          && request.value(forHTTPHeaderField: "Authorization") == "Bearer dummy")
      let token = try Provider.delta(#"data: {"choices":[{"delta":{"content":"سلام"}}]}"#)
      precondition(token == "سلام")
    }
    guard let url = english ?? (FileManager.default.fileExists(atPath: multi.path) ? multi : nil)
    else { throw Issue("Download the multilingual model first.") }
    let r = try Recognizer(url, "en")
    let f = try AVAudioFile(
      forReading: URL(fileURLWithPath: "/opt/homebrew/share/whisper-cpp/jfk.wav"))
    let b = AVAudioPCMBuffer(
      pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: b)
    let result = try r.decode(
      Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))))
    print(result)
    precondition(result.lowercased().contains("country"))
    let segment = Segmenter()
    var count = 0
    for x in [Float(0), 0.1, 0] {
      segment.push(Array(repeating: x, count: 10000)) { _, final, _ in if final { count += 1 } }
    }
    precondition(count == 1)
    let audio = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
    for fast in [false, true] {
      let split = Segmenter()
      var stitch = Stitcher()
      split.fast = fast
      var first = 0
      var time = 0
      var queued = 0.0
      for offset in stride(from: 0, to: audio.count + 8000, by: 320) {
        time += 320
        let frame =
          offset < audio.count
          ? Array(audio[offset..<min(audio.count, offset + 320)])
          : Array(repeating: Float(0), count: 320)
        split.push(frame) { samples, final, overlap in
          let start = Date()
          let t = stitch.clean((try? r.decode(samples)) ?? "", final: final, overlap: overlap)
          let duration = Date().timeIntervalSince(start)
          queued = max(queued, Double(time) / 16000) + duration
          print(
            fast ? "Fast" : "Balanced", final ? "final" : "preview", Double(time) / 16000, duration,
            t)
          if first == 0 && !t.isEmpty {
            first = time
            print("First local text", queued)
          }
        }
      }
      if fast { precondition(first > 0 && first <= 24000) }
    }
    let sem = DispatchSemaphore(value: 0)
    let capture = Listener(r) { t, failed in if !failed && !t.isEmpty { sem.signal() } }
    capture.consume(b)
    guard sem.wait(timeout: .now() + 20) == .success else { throw Issue("PCM test timed out") }
    print("PASS provider requests, streamed Persian, speech recognition, segmentation")
  } catch {
    print(error)
    exit(1)
  }
}
