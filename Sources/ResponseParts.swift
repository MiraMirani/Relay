import Foundation

struct ResponseParts {
  var points = [String]()
  var answer = [String]()
  var tips = [String]()

  init(_ text: String, options: LiveOptions, complete: Bool) {
    for raw in text.components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty else { continue }
      if !complete && ["POINT:", "ANSWER:", "TIP:"].contains(where: { $0.hasPrefix(line) }) { continue }
      let tip = line.hasPrefix("TIP:") || line.range(of: #"[\u0600-\u06FF]"#, options: .regularExpression) != nil
      let body = line.replacingOccurrences(of: #"^(?:POINT:|ANSWER:|TIP:)\s*"#, with: "", options: .regularExpression)
      let clean = body.replacingOccurrences(of: #"^(?:[•●▪*-]|\d+[.)])\s+"#, with: "", options: .regularExpression)
      guard !clean.isEmpty else { continue }
      if tip && options.advice { tips.append(body) }
      else if options.points && (line.hasPrefix("POINT:") || clean != body || !options.answer) {
        points.append(clean)
      } else if options.answer { answer.append(body) }
      else if options.advice { tips.append(body) }
    }
    // Recover cues from a prose-only reply without a second network request.
    if complete && options.points && points.isEmpty && !answer.isEmpty {
      let prose = answer.joined(separator: " ")
      points = prose.components(separatedBy: ". ").prefix(3).map { String($0.prefix(140)) + ($0.count > 140 ? "…" : "") }
      if points.count == 1 && points.first == prose { answer.removeAll() }
    }
  }

  var text: String { (points.map { "• " + $0 } + answer + tips).joined(separator: "\n") }
}
