import Foundation
import OSLog
import Testing

@testable import PrivateStore

/// Nothing a person would recognise may be readable without the key: not in the files, not in their
/// names, and not in anything the app could print.
struct PrivacyTests {
  static let secrets = [
    "Zebrawood", "Quillfeather", "Marrowstone", "Tanglefoot", "Ironbark", "Sallowthorn", "Wintergreen",
  ]

  let folder: TemporaryFolder
  let keys = KeyInMemory()

  init() throws { folder = try TemporaryFolder() }

  private func finds(_ secret: String, in data: Data) -> Bool {
    [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian].contains { encoding in
      secret.data(using: encoding).map { data.range(of: $0) != nil } == true
    }
  }

  private func fill(_ store: PrivateStore) async throws -> DocumentWork<Work> {
    let file = try folder.pdf("Zebrawood", as: "Quillfeather/Marrowstone.pdf")
    try await store.changeDetails { $0.list = [Detail(.own, "Tanglefoot", label: "Ironbark")] }
    let work = try await store.begin(opened(file), as: Work.self)
    let added = try await work.attach(Data("Zebrawood".utf8), named: "Sallowthorn.pdf")
    work.update(Work(text: "Wintergreen", attachments: [added]))
    try await work.flush()
    return work
  }

  @Test func nothingIsReadableOnDisk() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await fill(store)
    // One of each kind is set aside too, and one is left half written.
    let record = Inside(folder).record(work.document.value.uuidString)
    let key = StoreKey(try #require(keys.load()))

    // First, that this way of looking does find them once a record is opened.
    let opened = try RecordFile(record.path(), key: key, format: .released)
    #expect(finds("Wintergreen", in: try opened.body()))
    #expect(finds("Quillfeather", in: try opened.front()))

    var looked = 0
    func look() throws {
      for (name, contents) in try Inside(folder).snapshot() {
        for secret in Self.secrets {
          #expect(!name.contains(secret))
          #expect(!finds(secret, in: contents), "\(name)")
        }
        let path = folder.store.appending(path: name).path()
        var attributes = Data(count: 4096)
        let count = attributes.withUnsafeMutableBytes {
          listxattr(path, $0.baseAddress?.assumingMemoryBound(to: CChar.self), 4096, 0)
        }
        // macOS may add this one itself. It says which app wrote the file.
        let added = String(decoding: attributes.prefix(max(0, count)), as: UTF8.self).split(separator: "\0")
        #expect(added.allSatisfy { $0 == "com.apple.provenance" }, "\(added)")
        looked += 1
      }
    }
    try look()
    #expect(looked == 5)
    try await work.close()
    try record.change { $0[Header.byteCount + 1] ^= 1 }
    _ = try await PrivateStore.manual(folder, keys).documents()
    #expect(Inside(folder).names("aside").count == 1)
    try look()
  }

  /// What can be learned without the key. If this changes, docs/storage/PROTECTION.md has to change with it.
  @Test func theNamesOnDiskAreOnlyNumbers() async throws {
    _ = try await fill(try await PrivateStore.manual(folder, keys))
    let all = try FileManager.default.subpathsOfDirectory(atPath: folder.store.path())
    for name in all where !["index", "lock", "records", "aside", "incoming", "claims"].contains(name) {
      #expect(UUID(uuidString: URL(filePath: name).lastPathComponent) != nil, "\(name)")
    }
  }

  @Test func printingAnythingGivesNothingAway() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await fill(store)
    let file = try opened(folder.pdf("Zebrawood", as: "Quillfeather/Marrowstone.pdf"))
    let match = try await store.find(file)
    let attachment = try await work.attachment(try #require(try await work.attachments().first))
    let details = try await store.details()
    let values: [Any] = [
      file, match, try await store.documents(), attachment, details, details.list, details.list[0], store,
      Signature(strokes: [[.init(x: 1, y: 2)]]), ["nested": [details]],
    ]
    for value in values {
      var dumped = ""
      dump(value, to: &dumped)
      for text in ["\(value)", String(reflecting: value), dumped] {
        for secret in Self.secrets { #expect(!text.contains(secret), "\(text)") }
      }
    }
    #expect(!"\(Signature(strokes: [[.init(x: 1234.5, y: 2)]]))".contains("1234"))
  }

  @Test func everyProblemHasWordsWithoutDetails() {
    var all: [StoreProblem] = [
      .keyMissing, .keyDoesNotFit, .keyRefused, .keychainFailed(-1), .readOnly, .diskFull, .busy, .diskFailed(5),
      .madeByNewerVersion, .notUnderstood, .cannotBeEncoded, .tooLarge, .openElsewhere, .contentsChanged,
      .noSuchDocument, .noSuchAttachment, .forgotten, .storeReplaced, .closed,
      .partlyForgotten(.diskFailed(5), goesOn: true), .partlyForgotten(.diskFailed(5), goesOn: false),
    ]
    for what in Report.What.allCases {
      for why in Report.Why.allCases {
        for isSetAside in [true, false] {
          all.append(.unreadable(Report(what: what, why: why, isSetAside: isSetAside)))
        }
      }
    }
    let words = all.map(\.localizedDescription)
    #expect(Set(words).count == all.count)
    for text in words {
      #expect(text.hasSuffix(".") || text.hasSuffix(")"))
      #expect(!text.contains("StoreProblem") && !text.contains("/"))
    }
  }

  /// The system's log, including what macOS writes there while it works for the store.
  @Test func nothingReachesTheSystemLog() async throws {
    let start = Date()
    Logger().notice("a line to look for: \("Canarybird", privacy: .public)")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await fill(store)
    _ = try await store.documents().first?.locate()
    try await work.close()
    try Inside(folder).record(work.document.value.uuidString).change { $0[Header.byteCount + 1] ^= 1 }
    let again = try await PrivateStore.manual(folder, keys)
    _ = try await again.documents()
    try await again.forgetEverything()

    let log = try OSLogStore(scope: .currentProcessIdentifier)
    let lines = try log.getEntries(at: log.position(date: start)).map(\.composedMessage)
    #expect(lines.contains { $0.contains("Canarybird") })
    for secret in Self.secrets { #expect(!lines.contains { $0.contains(secret) }) }
  }
}
