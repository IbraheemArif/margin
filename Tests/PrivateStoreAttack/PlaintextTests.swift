import Foundation
import Testing

@testable import PrivateStore

/// Names, details and state that can be read without the key.
struct PlaintextTests {
  let place: Place
  init() throws { place = try Place() }

  @Test func nothingIsReadableInFilesNamesOrAttributes() async throws {
    let secret = "Quokkabird"
    let file = try place.pdf("\(secret).pdf", "\(secret) contents")
    let store = try await place.open()
    try await store.changeDetails { $0.list = [Detail(.own, secret, label: secret)] }
    let work = try await store.begin(opened(file), as: Work.self)
    _ = try await work.attach(Data(secret.utf8), named: "\(secret).pdf")
    work.update(Work(text: secret))
    try await work.close()
    try place.record(work.document).flipBit(at: 130)
    _ = try await place.open().documents()

    let needles = [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian].compactMap { secret.data(using: $0) }
      .flatMap { [$0, $0.base64EncodedData()] }
    let all = try FileManager.default.subpathsOfDirectory(atPath: place.store.path())
    #expect(all.count > 8)
    for name in all {
      #expect(!name.contains(secret))
      let path = place.store.appending(path: name).path()
      let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
      var names = [CChar](repeating: 0, count: max(size, 1))
      listxattr(path, &names, size, XATTR_NOFOLLOW)
      for attribute in names.split(separator: 0).map({
        String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self)
      }) {
        var value = Data(count: 4096)
        _ = value.withUnsafeMutableBytes { getxattr(path, attribute, $0.baseAddress, 4096, 0, XATTR_NOFOLLOW) }
        for needle in needles { #expect(value.range(of: needle) == nil) }
      }
      guard let data = FileManager.default.contents(atPath: path) else { continue }
      for needle in needles { #expect(data.range(of: needle) == nil, "\(name)") }
    }
  }

  /// What a crash report, a debugger's log or a careless print would show of the things handed out.
  @Test func printingWhatIsHandedOutShowsNothing() async throws {
    let secret = "Quokkabird"
    let file = try place.pdf("\(secret).pdf", "\(secret) contents")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    let id = try await work.attach(Data(secret.utf8), named: "\(secret).pdf")
    work.update(Work(text: secret))
    try await work.close()
    let resumed = try await store.resume(work.document, in: opened(file), as: Work.self)
    // So long that it isn't in the name of a thing or in an address by chance.
    let digits = "84219731"
    let things: [(String, Any)] = [
      ("store", store), ("work", work), ("restored work", resumed), ("match", try await store.find(opened(file))),
      ("attachment", try await resumed.attachment(id)), ("file", try opened(file)),
      ("signature", Signature(strokes: [[.init(x: 84_219_731.5, y: 1)]])),
    ]
    for (name, thing) in things {
      var dumped = ""
      dump(thing, to: &dumped)
      let text = "\(thing) \(String(reflecting: thing)) \(dumped)"
      #expect(!text.contains(secret) && !text.contains(digits), "\(name)")
    }
  }
}
