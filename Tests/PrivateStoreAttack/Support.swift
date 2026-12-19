import Foundation

@testable import PrivateStore

struct Work: Codable, Equatable, Sendable {
  var text: String
}

func opened(_ url: URL) throws -> OpenedFile { try OpenedFile(url: url, contents: Data(contentsOf: url)) }

/// Collects what a callback is told.
final class Heard<Value: Sendable>: Sendable {
  private let list = Guarded<[Value]>([])
  var all: [Value] { list.use { $0 } }
  func add(_ value: Value) { list.use { $0.append(value) } }
}

/// A folder with a store and some files in it, deleted when the test is over.
final class Place: Sendable {
  let url: URL
  let keys: KeyInMemory
  let reports = Heard<Report>()

  init(key: Data = Data(repeating: 0x42, count: 32), in parent: URL = .temporaryDirectory) throws {
    keys = KeyInMemory(key)
    url = parent.resolvingSymlinksInPath().appending(path: "attack-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    for case let item as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) ?? .init() {
      if item.hasDirectoryPath { chmod(item.path(percentEncoded: false), 0o700) }
    }
    try? FileManager.default.removeItem(at: url)
  }

  var store: URL { url.appending(path: "Private") }
  var index: URL { store.appending(path: "index") }
  func record(_ id: UUID) -> URL { store.appending(path: "records/\(id.uuidString)") }
  func record(_ id: DocumentID) -> URL { record(id.value) }

  func names(_ folder: String) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: store.appending(path: folder).path())) ?? []
  }

  func pdf(_ name: String, _ contents: String) throws -> URL {
    let file = url.appending(path: name)
    try Data(contents.utf8).write(to: file)
    return file
  }

  /// A store that only saves when it is told to. Each one is like another process: they share nothing
  /// but the folder and the key.
  func open(
    ifKeyIsLost: PrivateStore.LostKey = .explain, change: (inout PrivateStore.Options) -> Void = { _ in }
  ) async throws -> PrivateStore {
    var options = PrivateStore.Options()
    options.saveDelay = .seconds(3600)
    change(&options)
    return try await PrivateStore.open(at: store, keys: keys, ifKeyIsLost: ifKeyIsLost, options: options) {
      [reports] in reports.add($0)
    }
  }
}

extension URL {
  func flipBit(at place: Int) throws {
    var data = try Data(contentsOf: self)
    data[place] ^= 1
    try data.write(to: self)
  }
}

extension PrivateStore {
  @discardableResult
  func keep(_ text: String, on file: URL) async throws -> DocumentID {
    let work = try begin(opened(file), as: Work.self)
    work.update(Work(text: text))
    try await work.close()
    return work.document
  }

  /// What was last saved for a document, also while a window has it open. The file can be any.
  func saved(_ document: DocumentID, _ file: URL) async throws -> String? {
    try await begin(opened(file), copying: document, as: Work.self).restored?.text
  }

  /// The work that the store hands over for a file without asking anyone.
  func shown(for file: URL) async throws -> String? {
    guard case .same(let document) = try find(opened(file)) else { return nil }
    let work = try resume(document.id, in: opened(file), as: Work.self)
    try await work.close()
    return work.restored?.text
  }
}
