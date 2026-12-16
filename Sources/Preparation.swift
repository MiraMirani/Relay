import Foundation

struct Preparation {
  var answers: [String: String] = [:]
  var incomplete: [String] = []
  private static let heading = try! NSRegularExpression(
    pattern: #"(?i)^\s*(?:(\d{1,3})[.)]\s+|(?:q|question)\s*\d*\s*:\s*)(.+)$"#)

  init(_ document: String) {
    var question = "", lines = [String](), current = 0
    func finish() {
      guard !question.isEmpty else { return }
      let key = SavedQA.normalized(question)
      let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      if body.split(whereSeparator: { $0.isWhitespace }).count < 2 {
        incomplete.append(question)
      } else if answers[key] == nil { answers[key] = body }
      question = ""
      lines = []
    }
    for raw in document.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
      let line = String(raw)
      let clean = line.trimmingCharacters(in: .whitespaces)
      if clean.lowercased().hasPrefix("important kpis") || clean.hasPrefix("## ") {
        finish()
        continue
      }
      if let m = Self.heading.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
         let title = Range(m.range(at: 2), in: line) {
        let number = Range(m.range(at: 1), in: line).flatMap { Int(line[$0]) }
        let name = line[title].trimmingCharacters(in: .whitespaces)
        let lower = name.lowercased()
        let isPrompt = number == nil || name.hasSuffix("?") || name.hasSuffix("؟")
          || ["tell ", "describe ", "explain ", "walk ", "give ", "discuss "].contains(where: lower.hasPrefix)
        // Keep nested numbered lists (such as questions for the employer) in the answer.
        if isPrompt && (question.isEmpty || number == nil || number! > current) {
          finish()
          question = name
          current = number ?? 0
          continue
        }
        if !isPrompt && !name.hasSuffix(".") && (number ?? 0) <= current {
          finish()
          continue
        }
      }
      if !question.isEmpty {
        if lines.isEmpty && clean.isEmpty { continue }
        lines.append(lines.isEmpty ? line.replacingOccurrences(
          of: #"(?i)^\s*(a|answer)\s*:\s*"#, with: "", options: .regularExpression) : line)
      }
    }
    finish()
  }
}

extension Profile {
  var document: String { get { preparation ?? "" } set { preparation = newValue } }
  var extracted: Preparation { Preparation(document + "\n## Notes\n" + notes) }
  var context: [String:String] {
    ["CV": cv, "job": job, "facts": notes, "preparation": document]
  }
  var contextBytes: Int { context.values.reduce(0) { $0 + $1.utf8.count } }
  static let limit = 96000
  func checkedContext() throws -> [String:String] {
    guard contextBytes <= Self.limit else {
      throw Issue("Candidate text exceeds 96 KB. Shorten it before coaching. Nothing was truncated.")
    }
    return context
  }
}

struct ResponseClock {
  private let start = ProcessInfo.processInfo.systemUptime
  private var first: Double?
  mutating func label(done: Bool = false) -> String {
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    if first == nil { first = elapsed }
    let value = String(format: "First %.2fs", first ?? elapsed)
    return done ? value + String(format: " · Complete %.2fs", elapsed) : value
  }
}
