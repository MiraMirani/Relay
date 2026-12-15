import Foundation

// Short-time periodicity and spectral envelope are approximate cues only.
// Profiles live for the lifetime of one audio input.
struct VoiceTracker {
  struct Signature {
    var pitch: Double
    var envelope: [Double]
    func distance(_ other: Signature) -> Double {
      let timbre = zip(envelope, other.envelope).map { pow($0 - $1, 2) }.reduce(0, +)
      let semitones = abs(pitch - other.pitch)
      return hypot(semitones / 5.8, sqrt(timbre / Double(envelope.count)) / 8)
    }
  }
  private var profiles = [Signature]()
  private var last = 0
  private static let filters = [200, 320, 480, 650, 850, 1100, 1400, 1800, 2300, 2900, 3500].map {
    2 * cos(2 * Double.pi * Double($0) / 8000)
  }
  static func measure(_ samples: [Float]) -> Signature? {
    guard samples.count >= 6400 else { return nil }
    var notes = [Double]()
    var bands = Array(repeating: 0.0, count: filters.count)
    for base in stride(from: 0, through: samples.count - 800, by: 480) {
      var x = (0..<400).map { i in Double(samples[base + i * 2] + samples[base + i * 2 + 1]) * 0.5 }
      let mean = x.reduce(0, +) / 400
      for i in x.indices { x[i] -= mean }
      let energy = x.reduce(0) { $0 + $1 * $1 }
      guard energy > 0.004 else { continue }
      var best = 0.50
      var lag = 0
      for d in 22...107 {
        var cross = 0.0
        var power = 0.0
        for i in d..<400 {
          let a = x[i]
          let b = x[i - d]
          cross += a * b
          power += a * a + b * b
        }
        let score = 2 * cross / (power + 1e-9) - 0.001 * Double(d)
        if score > best {
          best = score
          lag = d
        }
      }
      guard lag > 0 else { continue }
      notes.append(12 * log2(8000 / Double(lag)))
      for (k, c) in filters.enumerated() {
        var a = 0.0
        var b = 0.0
        for v in x {
          let y = v + c * a - b
          b = a
          a = y
        }
        bands[k] += 10 * log10(max(1e-6, (a * a + b * b - c * a * b) / energy))
      }
    }
    guard notes.count >= 6 else { return nil }
    return Signature(
      pitch: notes.sorted()[notes.count / 2], envelope: bands.map { $0 / Double(notes.count) })
  }
  mutating func classify(_ samples: [Float], commit: Bool) -> Int {
    guard let sig = Self.measure(samples) else { return last }
    let scores = profiles.map { $0.distance(sig) }
    var index = scores.indices.min { scores[$0] < scores[$1] } ?? 0
    if !scores.isEmpty && scores[index] > 1.12 && profiles.count < 6 { index = profiles.count }
    if commit {
      if index == profiles.count {
        profiles.append(sig)
      } else if scores[index] < 0.88 {
        let prev = profiles[index]
        profiles[index] = Signature(
          pitch: 0.8 * prev.pitch + 0.2 * sig.pitch,
          envelope: zip(prev.envelope, sig.envelope).map { 0.8 * $0 + 0.2 * $1 })
      }
      last = index
    }
    return index
  }
}

struct ConversationBlock: Identifiable {
  let id: UUID
  let speaker: String
  var parts: [Turn]
  var original: String { parts.map { $0.text }.joined(separator: " ") }
  var translation: String {
    parts.compactMap { $0.result.components(separatedBy: "[[TIPS]]").first }.filter { !$0.isEmpty }
      .joined(separator: " ")
  }
  var tips: String {
    parts.compactMap { p in
      let chunks = p.result.components(separatedBy: "[[TIPS]]")
      return chunks.count > 1 ? chunks[1].trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }.joined(separator: "\n")
  }
  static func group(_ newestFirst: [Turn]) -> [Self] {
    var blocks = [Self]()
    for t in newestFirst.reversed() {
      if let b = blocks.last, b.speaker == t.speaker, b.parts.last?.session == t.session,
        t.speaker != "Typed", !t.breakBefore,
        t.time.timeIntervalSince(b.parts.last!.time) < 12
      {
        blocks[blocks.count - 1].parts.append(t)
      } else {
        blocks.append(Self(id: t.id, speaker: t.speaker, parts: [t]))
      }
    }
    return blocks
  }
}
