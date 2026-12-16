import AVFoundation
import Foundation

func tests() {
  do {
    let question = Turn(text: "Tell me about your work.", speaker: "Speaker 1")
    let legacy = try JSONEncoder().encode(Profile())
    var candidate = try JSONDecoder().decode(Profile.self, from: legacy)
    precondition(candidate.pairs.isEmpty)
    let exact = "I check the pump.\n  Then I check the valves.  "
    candidate.pairs.append(SavedQA(question: "Tell me about your work?", answer: exact))
    let restored = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(candidate))
    precondition(restored.match(question) == exact)
    precondition(restored.match(Turn(text: " TELL me   about your work ")) == exact)
    precondition(restored.match(Turn(text: "Tell me about your last work?")) == nil)
    precondition(restored.match(Turn(text: question.text, speaker: "Me")) == nil)
    precondition(restored.match(Turn(text: question.text, partial: true)) == nil)
    precondition(Profile().match(question) == nil)
    print("PASS profile compatibility, exact wording, near misses, drafts and speaker isolation")
    for mask in 0..<32 {
      let options = LiveOptions(translate: mask & 1 != 0, points: mask & 2 != 0,
        answer: mask & 4 != 0, advice: mask & 8 != 0, replies: mask & 16 != 0)
      precondition(options.cloud == (mask != 0))
      precondition(options.inline == (mask & 15 != 0))
      let prompt = options.instruction(for: question) ?? ""
      precondition(prompt.isEmpty == !options.inline)
      precondition(prompt.contains("natural Persian") == options.translate)
      precondition(prompt.contains("bullet points") == options.points)
      precondition(prompt.contains("spoken English") == options.answer)
      precondition(prompt.contains("coaching tip") == options.advice)
      for turn in [Turn(text: "Hello", partial: true), Turn(text: "Hi", speaker: "Me")] {
        precondition(!options.coach(turn))
        precondition((options.instruction(for: turn) != nil) == options.translate)
      }
      if !options.translate {
        precondition(options.formatted("[[NONE]]") == "")
        precondition(options.formatted("Example") == "[[TIPS]]Example")
      }
    }
    print("PASS 32 feature combinations, draft and microphone exclusions")
    precondition(ReplyMode.smart.accepts(question))
    precondition(!ReplyMode.manual.accepts(question))
    precondition(!ReplyMode.auto.accepts(Turn(text: "What about Python?", speaker: "Me")))
    precondition(!ReplyMode.smart.accepts(Turn(text: "Why this job?", partial: true)))
    precondition(!ReplyMode.smart.accepts(Turn(text: "How are you?")))
    precondition(ReplyMode.smart.accepts(Turn(text: "We are moving infrastructure to Azure.")))
    precondition(ReplyMode.smart.accepts(Turn(text: "Kan du beskrive prosjektet")))
    let statement = Turn(text: "The office is in Oslo.")
    precondition(!ReplyMode.smart.accepts(statement) && ReplyMode.auto.accepts(statement))
    print("PASS reply modes, speaker filtering, drafts and follow-up cues")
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
    let features = StreamingFeatures()
    var n = 0
    var state = SortformerStreamingState(config: .fastV2_1)
    let updater = SortformerStateUpdater(config: .fastV2_1)
    for _ in 0..<6 {
      features.append(audio)
      while let (mel, len, left, right) = features.next() {
        precondition(mel.count == len * 128 && mel.allSatisfy { $0.isFinite })
        let frames = len / 8
        let predictions = Array(repeating: [0.9,0.05,0.05,0.05] as [Float], count: 242).flatMap {
          $0
        }
        let r = try updater.streamingUpdate(
          state: &state, chunk: Array(repeating: Float(0.01), count: frames * 512),
          preds: predictions, leftContext: left / 8, rightContext: right / 8)
        precondition(r.confirmed.count == 24 && r.tentative.count == 28)
        n += 1
      }
    }
    precondition(n > 100 && state.spkcacheLength <= 188 && state.fifoLength <= 40)
    var decision = SpeakerTimeline()
    decision.append([0.9, 0, 0, 0], [0, 0.9, 0, 0])
    precondition(decision.speaker(1280, 2560, previous: 0, threshold: 0.5) == 1)
    decision.append([0, 0, 0.9, 0], [])
    precondition(decision.speaker(1280, 2560, previous: 1, threshold: 0.5) == 2)
    print("PASS Sortformer input, cache compression and speaker revisions", n)
    if CommandLine.arguments.contains("--with-sortformer") {
      let net = try SortformerEngine(at: SortformerEngine.url)
      try net.push(audio)
      precondition(net.timeline.end > 100 && net.timeline.confirmed.contains { $0 > 0.5 })
      print("PASS local Sortformer speech inference", net.timeline.end)
    }
    let token = UUID()
    let a = Turn(text: "Can you", speaker: "Speaker 1", session: token, result: "آیا")
    let b1 = Turn(
      text: "explain?", speaker: "Speaker 1", session: token,
      result: "توضیح می‌دهید؟[[TIPS]]Keep it short")
    let me = Turn(text: "Yes", speaker: "Me", session: token, result: "بله")
    let c = Turn(text: "Thank you", speaker: "Speaker 1", session: token)
    let blocks = ConversationBlock.group([c, me, b1, a])
    precondition(
      blocks.count == 3 && blocks[0].original == "Can you explain?"
        && blocks[0].translation == "آیا توضیح می‌دهید؟" && blocks[0].tips == "Keep it short"
        && blocks[1].speaker == "Me")
    var voices = VoiceTracker()
    func voiced(_ hz: Double) -> [Float] {
      (0..<24000).map { i in
        let t = Double(i) / 16000
        let angle = 2 * Double.pi * hz * t + sin(8 * t)
        return Float(0.2 * sin(angle) + 0.08 * sin(2 * angle) + 0.04 * sin(3 * angle))
      }
    }
    let ids = [118.0, 122.0, 220.0, 119.0].map { voices.classify(voiced($0), commit: true) }
    print("Synthetic voice clusters", ids)
    precondition(ids == [0, 0, 1, 0])
    var single = VoiceTracker()
    let speakerIDs = stride(from: 0, to: audio.count - 32000, by: 32000).map {
      single.classify(Array(audio[$0..<($0 + 32000)]), commit: true)
    }
    print("Single voice sample", speakerIDs)
    precondition(Set(speakerIDs).count == 1)
    print("PASS speaker changes, returning voice, translation grouping and coaching notes")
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
