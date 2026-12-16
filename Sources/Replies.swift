import Foundation

enum AssistantMode: String, CaseIterable {
  case manual = "Manual"
  case automatic = "Automatic"
}

struct AutomaticQuestions {
  private var last: (question: String, time: Date)?

  mutating func accept(_ question: String, at now: Date = Date()) -> Bool {
    let key = SavedQA.normalized(question)
    guard !key.isEmpty else { return false }
    if let last, key == last.question, now.timeIntervalSince(last.time) < 12 { return false }
    last = (key, now)
    return true
  }
}
