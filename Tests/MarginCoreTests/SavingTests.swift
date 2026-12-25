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

  /// In a later sitting, with the files as they were kept with the work: moved, changed or both.
  @Test func knowsTheOriginalsAgainThatWereKeptWithTheWork() throws {
    let files = FileManager.default
    let photo = folder.url.appending(path: "Photo.png")
    let picture = try PagePicture(PagesTests.picture(60, 80))
    try picture.data.write(to: photo)
    var packet = packet
    packet.protect(Original(photo, holding: picture.data, shownAs: picture))
    let kept = try JSONEncoder().encode(packet.originals)
    let originals = try JSONDecoder().decode([Original].self, from: kept)
    #expect(originals == packet.originals && originals.compactMap(\.picture) == [picture.digest])

    var later = Packet(try folder.open(RawPDF.pages(["OTHER"]).data, as: "other.pdf"))
    for original in originals { later.protect(original) }
    let moved = folder.url.appending(path: "Moved.png")
    try files.moveItem(at: photo, to: moved)
    let same = folder.url.appending(path: "The same on another disk.png")
    try picture.data.write(to: same)
    let handle = try FileHandle(forWritingTo: added)
    try handle.write(contentsOf: Data("changed".utf8))
    try handle.close()
    let addedNow = folder.url.appending(path: "Changed.pdf")
    try files.moveItem(at: added, to: addedNow)
    for file in [photo, moved, same, addedNow, added, original] {
      #expect(later.isOriginal(file), "\(file.lastPathComponent)")
      if files.fileExists(atPath: file.path) {
        #expect(throws: Problem.wouldReplaceSource) { try later.save(copy, to: file) }
      }
    }
    #expect(!later.isOriginal(folder.url.appending(path: "copy.pdf")))

    // The first version only noted the place.
    let place = try #require(Original(path: original.path))
    var older = Packet(try folder.open(RawPDF.pages(["OTHER"]).data, as: "other.pdf"))
    older.protect(place)
    try files.moveItem(at: original, to: folder.url.appending(path: "Original, filed.pdf"))
    #expect(older.isOriginal(folder.url.appending(path: "Original, filed.pdf")) && older.isOriginal(original))
    #expect(Original(path: "../a.pdf") == nil && Original(path: "/" + String(repeating: "a", count: 2_000)) == nil)
  }

  /// Each question is about a name of its own, because other tests ask as well.
  @Test func waitsOnceForADiskThatSaysNothing() async {
    let gate = DispatchSemaphore(value: 0)
    let (silent, good) = ("silent \(UUID().uuidString)", "good \(UUID().uuidString)")
    let ask = { @Sendable (limit: Duration) in
      SilentDisk.answers(about: [silent, good], called: { $0 }, within: limit) { name in
        if name == silent { gate.wait() }
        return name.count
      }
    }
    #expect(ask(.seconds(1)) == [nil, good.count])
    let start = ContinuousClock.now
    #expect(ask(.seconds(60)) == [nil, good.count], "nobody asks it again while it says nothing")
    #expect(start.duration(to: .now) < .seconds(30))
    gate.signal()
    // It is there again.
    gate.signal()
    var answer: [Int?] = [nil]
    for _ in 0..<500 where answer[0] == nil {
      try? await Task.sleep(for: .milliseconds(10))
      gate.signal()
      answer = ask(.seconds(5))
    }
    #expect(answer == [silent.count, good.count])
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
