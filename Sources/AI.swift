import Foundation
import Security

enum Provider: String, CaseIterable {
  case deep = "DeepSeek"
  case open = "OpenAI"
  var endpoint: String {
    self == .deep
      ? "https://api.deepseek.com/chat/completions" : "https://api.openai.com/v1/chat/completions"
  }
  var model: String { self == .deep ? "deepseek-flash" : "gpt-4.1-mini" }
  var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.interview.relay", kSecAttrAccount as String: rawValue,
    ]
  }
  func key() -> String {
    var q = query
    var item: CFTypeRef?
    q[kSecReturnData as String] = true
    guard SecItemCopyMatching(q as CFDictionary, &item) == 0, let data = item as? Data else {
      return ""
    }
    return String(decoding: data, as: UTF8.self)
  }
  func save(_ key: String) throws {
    let attr = [kSecValueData as String: Data(key.utf8)]
    var status = SecItemUpdate(query as CFDictionary, attr as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(query.merging(attr) { _, b in b } as CFDictionary, nil)
    }
    guard status == 0 else { throw Issue("Keychain error \(status)") }
  }
  func request(_ token: String, _ model: String, _ instruction: String, _ content: String) throws
    -> URLRequest
  {
    guard !token.isEmpty else { throw Issue("Save your \(rawValue) key in Setup first.") }
    var r = URLRequest(url: URL(string: endpoint)!, timeoutInterval: 35)
    r.httpMethod = "POST"
    r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body: [String: Any] = [
      "model": model, "stream": true,
      "messages": [
        ["role": "system", "content": instruction], ["role": "user", "content": content],
      ],
    ]
    if self == .deep { body["thinking"] = ["type": "disabled"] }
    r.httpBody = try JSONSerialization.data(withJSONObject: body)
    return r
  }
  static func delta(_ line: String) throws -> String {
    guard line.hasPrefix("data:") && !line.contains("[DONE]") else { return "" }
    let obj = try JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
    if obj?["error"] != nil { throw Issue("Provider interrupted the response.") }
    let choices = obj?["choices"] as? [[String: Any]]
    return (choices?.first?["delta"] as? [String: Any])?["content"] as? String ?? ""
  }
  static func stream(_ r: URLRequest, update: @escaping @MainActor (String) -> Void) async throws {
    let (bytes, response) = try await URLSession.shared.bytes(for: r)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard code == 200 else {
      throw Issue("HTTP \(code) • Check key, model, credits and rate limits.")
    }
    var result = ""
    for try await line in bytes.lines {
      try Task.checkCancellation()
      if line == "data: [DONE]" { break }
      let part = try delta(line)
      if !part.isEmpty {
        result += part
        await update(result)
      }
    }
    if result.isEmpty { throw Issue("No text returned by provider.") }
  }
}
