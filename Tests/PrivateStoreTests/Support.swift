import Foundation
import Testing

@testable import PrivateStore

/// A folder of its own for every test, deleted when the test is over.
final class TemporaryFolder: Sendable {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "store-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    // Some tests take away the permission to delete.
    for case let folder as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) ?? .init() {
      if folder.hasDirectoryPath { chmod(folder.path(percentEncoded: false), 0o700) }
    }
    try? FileManager.default.removeItem(at: url)
  }

  var store: URL { url.appending(path: "Private") }

  /// Writes a file that stands in for a PDF. The store never looks at what is in one.
  func pdf(_ contents: String, as name: String = "a.pdf") throws -> URL {
    let file = url.appending(path: name)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contents.utf8).write(to: file)
    return file
  }
}

func opened(_ url: URL) throws -> OpenedFile { try OpenedFile(url: url, contents: Data(contentsOf: url)) }

struct Work: Codable, Equatable, Sendable {
  var text: String
  var number = 0.0
  var attachments: [AttachmentID] = []
}

/// Collects what a callback is told.
final class Heard<Value: Sendable>: Sendable {
  private let list = Guarded<[Value]>([])
  var all: [Value] { list.use { $0 } }
  func add(_ value: Value) { list.use { $0.append(value) } }
}

/// What is in a store's folder, for looking at it from the outside and for damaging it.
struct Inside {
  let url: URL
  init(_ folder: TemporaryFolder) { url = folder.store }

  var index: URL { url.appending(path: "index") }
  func names(_ folder: String) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: url.appending(path: folder).path())) ?? []).sorted()
  }
  func record(_ name: String) -> URL { url.appending(path: "records/\(name)") }

  /// Records of one kind. The kind is the only thing about a record that can be read from outside.
  func records(_ kind: Kind) throws -> [URL] {
    try names("records").map(record).filter { try Data(contentsOf: $0).dropFirst(10).first == kind.rawValue }
  }

  /// Every file with its contents, to show that nothing at all changed.
  func snapshot() throws -> [String: Data] {
    var all: [String: Data] = [:]
    let names = try FileManager.default.subpathsOfDirectory(atPath: url.path())
    for name in names where name != "lock" {
      var isFolder: ObjCBool = false
      let path = url.appending(path: name).path()
      if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue {
        all[name] = try Data(contentsOf: URL(filePath: path))
      }
    }
    return all
  }
}

extension URL {
  func change(_ body: (inout Data) -> Void) throws {
    var data = try Data(contentsOf: self)
    body(&data)
    try data.write(to: self)
  }
}

extension PrivateStore {
  /// A store that saves when it is told to and not on its own, so that tests don't depend on time.
  static func manual(
    _ folder: TemporaryFolder, _ keys: any KeyKeeper, ifKeyIsLost: LostKey = .explain, reports: Heard<Report>? = nil,
    change: (inout Options) -> Void = { _ in }
  ) async throws -> PrivateStore {
    var options = Options()
    options.saveDelay = .seconds(3600)
    change(&options)
    return try await open(at: folder.store, keys: keys, ifKeyIsLost: ifKeyIsLost, options: options) {
      reports?.add($0)
    }
  }

  /// Saves work on a file and closes it.
  @discardableResult
  func keep(_ text: String, on file: URL) async throws -> DocumentID {
    let work = try begin(opened(file), as: Work.self)
    work.update(Work(text: text))
    try await work.close()
    return work.document
  }

  func text(on file: URL) async throws -> String? {
    guard case .same(let document) = try find(opened(file)) else { return nil }
    let work = try resume(document.id, in: opened(file), as: Work.self)
    try await work.close()
    return work.restored?.text
  }
}

extension Match {
  var isNone: Bool { self == .none }
  var same: DocumentID? { if case .same(let document) = self { document.id } else { nil } }
  var changed: DocumentID? { if case .changed(let document) = self { document.id } else { nil } }
  var several: [DocumentID]? { if case .several(let all) = self { all.map(\.id) } else { nil } }
  var sameContents: [DocumentID]? { if case .sameContents(let all) = self { all.map(\.id) } else { nil } }
}

/// Runs the developer tool as a second process.
struct Tool {
  static let keyBytes = Data(repeating: 0x42, count: 32)
  static var keys: KeyInMemory { KeyInMemory(keyBytes) }
  static let keyText = String(repeating: "42", count: 32)

  private final class Here {}

  let process = Process()
  private let output = Pipe()
  // `waitUntilExit` waits with a run loop, and on the threads that tests run on it can wait forever.
  private let ended = DispatchGroup()

  init(all arguments: [String]) throws {
    // `swift test` puts both next to each other.
    process.executableURL = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "store-check")
    process.arguments = arguments
    process.standardOutput = output
    ended.enter()
    process.terminationHandler = { [ended] _ in ended.leave() }
    try process.run()
  }

  /// Everything it said until it ended.
  @discardableResult
  func finish() async -> String {
    // Not on the threads that all tests and tasks share, which waiting would take away from them.
    let reader = output.fileHandleForReading
    let data = await withCheckedContinuation { done in
      DispatchQueue.global().async { done.resume(returning: reader.readDataToEndOfFile()) }
    }
    await withCheckedContinuation { done in ended.notify(queue: .global()) { done.resume() } }
    return String(decoding: data, as: UTF8.self)
  }

  /// Waits for its first words.
  func firstWords() -> String { String(decoding: output.fileHandleForReading.availableData, as: UTF8.self) }

  func kill() { Darwin.kill(process.processIdentifier, SIGKILL) }

  var wasKilled: Bool { process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL }
}
