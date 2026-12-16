import AVFoundation
import SwiftUI
import Foundation

func tests() {
  func highlighted(_ line: String, bullet: Bool = false) -> String {
    let value = highlightedAnswer(line, bullet: bullet)
    return value.runs.filter { $0.foregroundColor != nil }.map { String(value[$0.range].characters) }.joined()
  }
  precondition(highlighted("My biggest strength is taking ownership — for example at Snappfood").isEmpty)
  precondition(highlighted("Ownership — follow up", bullet: true) == "Ownership")
  precondition(highlighted("**This is far too long** and **unfinished").isEmpty)
  precondition(highlighted("**Data skills** and **ownership** — example") == "Data skillsownership")
  print("PASS bullet-only dash highlighting and short, complete phrases")
  let display = CGRect(x: -1400, y: 50, width: 1400, height: 850)
  let original = CGRect(x: -1200, y: 650, width: 920, height: 210)
  let dragged = resizedAnswerFrame(original, from: .zero, to: CGPoint(x: 55, y: -70), screen: display)
  precondition(dragged.width == 975 && dragged.height == original.height && dragged.maxY == original.maxY)
  print("PASS floating resize dimensions and anchor")
  let suite = "relay-test-" + UUID().uuidString
  let prefs = UserDefaults(suiteName: suite)!
  defer { prefs.removePersistentDomain(forName: suite) }
  prefs.set(true, forKey: "fixedAnswerSize")
  prefs.set(210.0, forKey: "answerHeight38")
  rememberAnswerWidth(dragged.width, defaults: prefs)
  for height in [40.0, 850.0, 320.0] {
    let next = responseFrame(original, contentHeight: height, screen: display, defaults: prefs)
    precondition(next.width == dragged.width && next.height == min(838, max(100, height + 2)))
    precondition(display.contains(next))
  }
  prefs.removeObject(forKey: "answerWidth38")
  precondition(responseFrame(CGRect(x: -1200, y: 600, width: 84, height: 160), contentHeight: 200, screen: display, defaults: prefs).width >= 420)
  for intent: SpeechIntent? in [.statement, .incomplete, nil, .question] {
    let prompt = LiveOptions().manualPrompt(intent)
    precondition(prompt.contains("follow-up question") && !prompt.contains("confirmed interview question"))
  }
  print("PASS legacy height lock ignored, width persistence, narrow frame recovery and manual follow-up prompt")
  let expanded = fittedAnswerFrame(original, height: 467.4, screen: display)
  precondition(expanded.height >= 468 && expanded.maxY == original.maxY && expanded.width == original.width)
  let shrunk = fittedAnswerFrame(expanded, height: 55, screen: display)
  precondition(shrunk.height == 100 && shrunk.maxY == original.maxY)
  let tall = fittedAnswerFrame(original, height: 1700, screen: display)
  precondition(display.contains(tall) && tall.height == 838)
  print("PASS floating growth, shrink, top anchor and screen bounds")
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
    var sample = Profile()
    sample.notes = String(repeating: "x", count: 20500) + "\r\n1. Tell me about yourself.\r\nMy exact answer.\r\n• One\r\n• Two\r\n2. Which project?\r\nfragment"
    sample.document = "Q: How did you measure it?\nA: I compared repeat bookings."
    let decoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(sample))
    precondition(decoded.match(Turn(text: "Tell me about yourself?")) == "My exact answer.\n• One\n• Two")
    precondition(decoded.match(Turn(text: "Which project?")) == nil)
    precondition(decoded.extracted.incomplete.count == 1)
    precondition(decoded.match(Turn(text: "How did you measure it")) == "I compared repeat bookings.")
    precondition(decoded.match(Turn(text: "How did you measure it", partial: true)) == nil)
    let full = try decoded.checkedContext()
    precondition(full["facts"] == sample.notes && full["preparation"] == sample.document)
    sample.cv = String(repeating: "a", count: Profile.limit)
    precondition((try? sample.checkedContext()) == nil)
    var clock = ResponseClock()
    let first = clock.label()
    precondition(clock.label(done: true).hasPrefix(first + " · Complete"))
    print("PASS long profile, prepared answers, incomplete answer, request budget and timing")
    let mixed = ResponseParts("ANSWER: I listen carefully.\nPOINT: Listening — Ask questions.\n- Teamwork", options: LiveOptions(), complete: true)
    precondition(mixed.text == "• Listening — Ask questions.\n• Teamwork\nI listen carefully.")
    precondition(ResponseParts("1. Ask questions", options: LiveOptions(answer: false), complete: true).text == "• Ask questions")
    precondition(ResponseParts("I listen. I help.", options: LiveOptions(), complete: true).points.count == 2)
    precondition(ResponseParts("ANSWER: Hello", options: LiveOptions(points: false), complete: true).text == "Hello")
    print("PASS bullet ordering, points only, prose fallback and answer only")
    let defaults = LiveOptions()
    precondition(defaults.mode == .manual && defaults.translate && defaults.points && defaults.answer && !defaults.advice)
    var recent = AutomaticQuestions()
    let now = Date()
    precondition(recent.accept("Why here?", at: now))
    precondition(!recent.accept("why here", at: now.addingTimeInterval(11)))
    precondition(recent.accept("Why here?", at: now.addingTimeInterval(12)))
    print("PASS manual defaults and automatic duplicate suppression")
    for mask in 0..<32 {
      let options = LiveOptions(translate: mask & 1 != 0, points: mask & 2 != 0,
        answer: mask & 4 != 0, advice: mask & 8 != 0, mode: mask & 16 != 0 ? .automatic : .manual)
      precondition(options.cloud == (mask & 15 != 0))
      precondition(options.inline == (mask & 15 != 0))
      let prompt = options.answerPrompt
      precondition(options.coach(question) == options.coaching)
      precondition(prompt.contains("bullet points") == options.points)
      precondition(prompt.contains("spoken English") == options.answer)
      precondition(prompt.contains("coaching tip") == options.advice)
      precondition(!options.coach(Turn(text: "Hi", speaker: "Me")))
      precondition(!options.coach(Turn(text: "Hi", partial: true)))
    }
    print("PASS 32 feature combinations, draft and microphone exclusions")
    for label in ["statement", "incomplete", "greeting"] {
      precondition(Assessment(label + " 0\nسلام")?.intent.needsAnswer == false)
    }
    for label in ["question", "request", "indirect"] {
      precondition(Assessment(label + " 1")?.intent.needsAnswer == true)
    }
    precondition(Assessment("question 4") == nil && Assessment("maybe") == nil)
    precondition(Assessment("statement 0\nسلام")?.translation == "سلام")
    let early = Turn(text: "Tell me about", speaker: "Speaker 1")
    var late = Turn(text: "yourself?", speaker: early.speaker, session: early.session)
    let split = SpeechContext([late,early],0)
    precondition(split.prepared(in: decoded)?.1 == "My exact answer.\n• One\n• Two")
    precondition(Set(split.speechOnly.keys) == ["latest","previous"])
    precondition(split.previous.contains(early.text))
    late.speaker = "Me"
    precondition(SpeechContext([late,early],0).prepared(in: decoded) == nil)
    late.session = UUID()
    precondition(SpeechContext([late,early],0).previous.isEmpty)
    print("PASS intent routing, fail-closed parsing, split questions, speech-only payloads")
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
    // Simulate termination with the recognizer and its listener still retained.
    withExtendedLifetime(capture) {
      Recognizer.shutdown()
      Recognizer.shutdown()
      precondition((try? r.decode([0])) == nil)
      precondition((try? Recognizer(url, "en")) == nil)
    }
    print("PASS shutdown with retained listener, repeat cleanup and late work")
  } catch {
    print(error)
    exit(1)
  }
}
