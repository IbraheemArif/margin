import Foundation
import Testing

@testable import MarginCore

struct SavingTests {
  let folder: TemporaryFolder
  var packet: Packet
  let original: URL
  let added: URL
  let copy: Data

  init() throws {
    folder = try TemporaryFolder()
    original = try folder.write(RawPDF.pages(["ONE"]).data, as: "original.pdf")
    added = try folder.write(RawPDF.pages(["TWO"]).data, as: "added.pdf")
    packet = Packet(try SourceFile(opening: original))
    try packet.append(SourceFile(opening: added))
    copy = try Export.data(for: packet.pages)
  }

  private func expectRefused(_ destination: URL) throws {
    let before = try (Data(contentsOf: original), Data(contentsOf: added), folder.names)
    #expect(throws: Problem.wouldReplaceSource) { try packet.save(copy, to: destination) }
    let after = try (Data(contentsOf: original), Data(contentsOf: added), folder.names)
    #expect(before == after)
  }

  @Test func savesANewFileAndNothingElse() throws {
    let destination = folder.url.appending(path: "copy.pdf")
    try packet.save(copy, to: destination)
    #expect(try Data(contentsOf: destination) == copy)
    #expect(try folder.names == ["added.pdf", "copy.pdf", "original.pdf"])
  }

  @Test func replacesAnUnrelatedFile() throws {
    let destination = try folder.write(Data("old".utf8), as: "copy.pdf")
    try packet.save(copy, to: destination)
    #expect(try Data(contentsOf: destination) == copy)
    #expect(try folder.names == ["added.pdf", "copy.pdf", "original.pdf"])
  }

  @Test func neverReplacesAnOpenedOrAddedFile() throws {
    try expectRefused(original)
    try expectRefused(added)
    try expectRefused(folder.url.appending(path: "nothing/../added.pdf"))
  }

  @Test mutating func protectsAFileWhosePagesWereRemoved() throws {
    try packet.takeOut(packet.pages[1].id)
    try expectRefused(added)
    packet.undo()
    packet.undo()
    try expectRefused(added)
  }

  @Test func seesThroughLinks() throws {
    let files = FileManager.default
    let symbolic = folder.url.appending(path: "symbolic.pdf")
    try files.createSymbolicLink(at: symbolic, withDestinationURL: added)
    try expectRefused(symbolic)

    let hard = folder.url.appending(path: "hard.pdf")
    try files.linkItem(at: original, to: hard)
    try expectRefused(hard)

    let elsewhere = folder.url.appending(path: "elsewhere")
    try files.createSymbolicLink(at: elsewhere, withDestinationURL: folder.url)
    try expectRefused(elsewhere.appending(path: "original.pdf"))
  }

  @Test func seesThroughDifferentCapitals() throws {
    let shouted = folder.url.appending(path: "ORIGINAL.PDF")
    guard FileManager.default.fileExists(atPath: shouted.path) else { return }
    try expectRefused(shouted)
  }

  @Test func protectsAFileThatWasOpenedThroughALink() throws {
    let link = folder.url.appending(path: "link.pdf")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
    let packet = Packet(try SourceFile(opening: link))
    #expect(throws: Problem.wouldReplaceSource) { try packet.save(copy, to: original) }
  }

  /// Most apps save by writing a new file and swapping it in, so the name leads to a new file.
  @Test func protectsAFileThatAnotherAppSavedSince() throws {
    try RawPDF.pages(["NEWER"]).data.write(to: added, options: .atomic)
    try expectRefused(added)
  }

  @Test func leavesNothingBehindWhenSavingFails() throws {
    let files = FileManager.default
    let closed = folder.url.appending(path: "closed", directoryHint: .isDirectory)
    try files.createDirectory(at: closed, withIntermediateDirectories: false)
    let existing = closed.appending(path: "copy.pdf")
    try Data("old".utf8).write(to: existing)
    try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: closed.path)
    defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path) }

    for name in ["copy.pdf", "new.pdf"] {
      #expect(throws: (any Error).self) {
        try packet.save(copy, to: closed.appending(path: name))
      }
    }
    #expect(try files.contentsOfDirectory(atPath: closed.path) == ["copy.pdf"])
    #expect(try Data(contentsOf: existing) == Data("old".utf8))
  }
}
