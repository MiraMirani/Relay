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
      segment.push(Array(repeating: x, count: 10000)) { _ in count += 1 }
    }
    precondition(count == 1)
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
