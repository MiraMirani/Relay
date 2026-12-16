import CoreML
import CryptoKit
import Foundation

struct RelayArrays {
  func createAlignedArray(shape: [NSNumber], dataType: MLMultiArrayDataType) throws -> MLMultiArray
  {
    try MLMultiArray(shape: shape, dataType: dataType)
  }
  func optimizedCopy(from values: [Float], to target: MLMultiArray, pad: Bool) {
    precondition(values.count <= target.count && target.dataType == .float32)
    let ptr = target.dataPointer.assumingMemoryBound(to: Float.self)
    values.withUnsafeBufferPointer {
      if let start = $0.baseAddress { ptr.update(from: start, count: values.count) }
    }
    if pad { (ptr + values.count).update(repeating: 0, count: target.count - values.count) }
  }
}

struct SpeakerTimeline {
  var confirmed = [Float](), tentative = [Float]()
  var first = 0
  var end: Int { first + confirmed.count / 4 }
  mutating func append(_ stable: [Float], _ draft: [Float]) {
    confirmed += stable
    tentative = draft
    if confirmed.count > 4 * 1500 {
      confirmed.removeFirst(4 * 250)
      first += 250
    }
  }
  func speaker(_ start: Int, _ stop: Int, previous: Int, threshold: Float) -> Int {
    var votes = [Float](repeating: 0, count: 4)
    let lo = max(first, start / 1280)
    let hi = min(end + tentative.count / 4, (stop + 1279) / 1280)
    guard hi > lo else { return previous }
    for frame in lo..<hi {
      let base = 4 * (frame - (frame < end ? first : end))
      for channel in 0..<4 {
        let p = frame < end ? confirmed[base + channel] : tentative[base + channel]
        if p >= threshold { votes[channel] += p }
      }
    }
    guard let winner = votes.indices.max(by: { votes[$0] < votes[$1] }), votes[winner] >= 0.7 else {
      return previous
    }
    return votes[winner] > votes[previous] * 1.12 ? winner : previous
  }
}

final class SortformerEngine {
  static let folder = "Sortformer_v2.1.mlmodelc"
  static var url: URL { support.appendingPathComponent(folder) }
  let config = SortformerConfig.fastV2_1
  let features = StreamingFeatures()
  let model: SortformerModels
  let updater: SortformerStateUpdater
  var state: SortformerStreamingState
  var timeline = SpeakerTimeline()
  init(at url: URL) throws {
    let options = MLModelConfiguration()
    options.computeUnits = .cpuOnly
    let net = try MLModel(contentsOf: url, configuration: options)
    let inputs = net.modelDescription.inputDescriptionsByName
    for (key, shape) in [
      "chunk": [1, 112, 128], "fifo": [1, 40, 512], "spkcache": [1, 188, 512],
    ] {
      guard inputs[key]?.multiArrayConstraint?.shape.map({ $0.intValue }) == shape else {
        throw Issue("Incompatible Sortformer input: " + key)
      }
    }
    model = try SortformerModels(config: config, main: net)
    updater = SortformerStateUpdater(config: config)
    state = SortformerStreamingState(config: config)
  }
  func push(_ audio: [Float]) throws {
    features.append(audio)
    while let (mel, count, left, right) = features.next() {
      let out = try model.runMainModel(
        chunk: mel, chunkLength: count, spkcache: state.spkcache,
        spkcacheLength: state.spkcacheLength, fifo: state.fifo, fifoLength: state.fifoLength,
        config: config)
      let n = out.chunkLength
      guard (13...14).contains(n), out.chunkEmbeddings.count >= n * 512,
        out.predictions.count >= (state.spkcacheLength + state.fifoLength + n) * 4,
        out.predictions.allSatisfy({ $0.isFinite })
      else { throw Issue("Unexpected Sortformer output.") }
      let update = try updater.streamingUpdate(
        state: &state, chunk: Array(out.chunkEmbeddings.prefix(n * 512)), preds: out.predictions,
        leftContext: (left + 4) / 8, rightContext: (right + 7) / 8)
      timeline.append(update.confirmed, update.tentative)
    }
  }
}

enum SpeakerInstall {
  static let repo = "FluidInference/diar-streaming-sortformer-coreml"
  struct Head: Decodable { let sha: String }
  struct Entry: Decodable {
    struct LFS: Decodable { let oid: String }
    let type: String, path: String, oid: String, size: Int
    let lfs: LFS?
  }
  static func get<T: Decodable>(_ path: String) async throws -> T {
    let (bytes, res) = try await URLSession.shared.data(
      from: URL(string: "https://huggingface.co/api/models/" + repo + path)!)
    guard (res as? HTTPURLResponse)?.statusCode == 200 else {
      throw Issue("Cannot read the Sortformer model index. Check the internet connection.")
    }
    return try JSONDecoder().decode(T.self, from: bytes)
  }
  static func validate(_ folder: URL) throws {
    let engine = try SortformerEngine(at: folder)
    try engine.push(Array(repeating: 0, count: 32000))
    guard engine.timeline.end >= 12 else {
      throw Issue("Sortformer did not produce streaming frames.")
    }
  }
  static func install(_ report: @escaping @MainActor (String) -> Void) async throws {
    let fm = FileManager.default
    let target = SortformerEngine.url
    if fm.fileExists(atPath: target.path) {
      try validate(target)
      return
    }
    let head: Head = try await get("")
    guard head.sha.count == 40, head.sha.allSatisfy({ $0.isHexDigit }) else {
      throw Issue("Invalid model revision.")
    }
    let prefix = SortformerEngine.folder + "/"
    let list: [Entry] = try await get(
      "/tree/" + head.sha + "/" + SortformerEngine.folder + "?recursive=true")
    let files = list.filter { $0.type == "file" }
    guard !files.isEmpty, files.count <= 48 else { throw Issue("The model file list has changed.") }
    let tmp = support.appendingPathComponent(UUID().uuidString + ".mlmodelc")
    defer { try? fm.removeItem(at: tmp) }
    for (i, item) in files.enumerated() {
      let name = String(item.path.dropFirst(prefix.count))
      guard item.path.hasPrefix(prefix), !name.contains(".."), !name.hasPrefix("/"), !name.isEmpty,
        name.allSatisfy({ $0.isLetter || $0.isNumber || "._-/".contains($0) }),
        item.size < 800_000_000
      else { throw Issue("Unexpected model file.") }
      await report("Sortformer • Downloading file " + String(i + 1) + " of " + String(files.count))
      let path = tmp.appendingPathComponent(name)
      try fm.createDirectory(
        at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
      let address = URL(
        string: "https://huggingface.co/" + repo + "/resolve/" + head.sha + "/" + item.path)!
      let (file, res) = try await URLSession.shared.download(from: address)
      guard (res as? HTTPURLResponse)?.statusCode == 200 else {
        throw Issue("Download failed for " + name)
      }
      let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
      guard bytes.count == item.size else { throw Issue("Incomplete download for " + name) }
      if let lfs = item.lfs {
        guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == lfs.oid
        else { throw Issue("Invalid model checksum for " + name) }
      } else {
        var hash = Insecure.SHA1()
        hash.update(data: Data(("blob " + String(bytes.count) + "\0").utf8))
        hash.update(data: bytes)
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == item.oid else {
          throw Issue("Invalid file checksum for " + name)
        }
      }
      try fm.moveItem(at: file, to: path)
    }
    await report("Testing Sortformer on this Mac…")
    try validate(tmp)
    try fm.moveItem(at: tmp, to: target)
  }
}
