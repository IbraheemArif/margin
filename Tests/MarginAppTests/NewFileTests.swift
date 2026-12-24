import Foundation
import PrivateStore
import Testing

@testable import MarginApp

/// A finished PDF that comes into a folder in which anything may be, and in which others write too.
@Suite("A finished PDF in a folder")
struct NewFileTests {
  private func inFolder(_ work: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "new-file-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
      try? FileManager.default.removeItem(at: folder)
    }
    try await work(folder)
  }

  /// Everything in it, hidden files too.
  private func names(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
  }

  private func contents(_ folder: URL, _ name: String) -> String? {
    (try? Data(contentsOf: folder.appending(path: name))).map { String(decoding: $0, as: UTF8.self) }
  }

  @Test("A name that is taken gets the next number, also by a folder, a broken link or other capitals and accents")
  func numbers() async throws {
    try await inFolder { folder in
      let files = FileManager.default
      try Data("mine".utf8).write(to: folder.appending(path: "LEASE.pdf"))
      try files.createDirectory(at: folder.appending(path: "Lease 2.pdf"), withIntermediateDirectories: true)
      try files.createSymbolicLink(
        at: folder.appending(path: "Lease 3.pdf"), withDestinationURL: folder.appending(path: "nowhere"))
      for expected in ["Lease 4.pdf", "Lease 5.pdf"] {
        let file = try NewFile.write(Data(expected.utf8), named: .plain("Lease"), in: folder)
        #expect(file.lastPathComponent == expected && contents(folder, expected) == expected)
      }
      #expect(contents(folder, "LEASE.pdf") == "mine")
      #expect(try names(in: folder).count == 5 && !files.fileExists(atPath: folder.appending(path: "nowhere").path))

      // The same letter, written as one sign and as two.
      try Data("mine".utf8).write(to: folder.appending(path: "R\u{E9}sum\u{E9}.pdf"))
      let file = try NewFile.write(Data("new".utf8), named: .plain("RE\u{301}SUME\u{301}"), in: folder)
      #expect(file.lastPathComponent.hasSuffix(" 2.pdf") && contents(folder, "R\u{E9}sum\u{E9}.pdf") == "mine")
    }
  }

  @Test("Many that write the same name at the same moment all get their own file", arguments: [false, true])
  func sameMoment(claims: Bool) async throws {
    try await inFolder { folder in
      let naming: NewFile.Naming = { claims ? NewFile.byClaiming($0, $1) : NewFile.exclusively($0, $1) }
      var written: [(file: URL, words: String)] = []
      try await withThrowingTaskGroup(of: (URL, String).self) { group in
        for number in 0..<40 {
          let words = "copy \(number)"
          group.addTask {
            if number % 4 == 0 { return (Self.another(words, in: folder), words) }
            return (try NewFile.write(Data(words.utf8), named: .plain("Lease"), in: folder, naming: naming), words)
          }
        }
        for try await one in group { written.append((one.0, one.1)) }
      }
      #expect(Set(written.map(\.file)).count == 40)
      for (file, words) in written {
        #expect(contents(folder, file.lastPathComponent) == words, "nobody's file was replaced")
      }
      #expect(try names(in: folder).count == 40, "and nothing else is left")
    }
  }

  @Test("Names that the Mac can't use are made into ones that it can")
  func unusableNames() async throws {
    try await inFolder { folder in
      let emoji = String(repeating: "👩‍👩‍👧‍👦", count: 90)
      for name in [
        "a/b:c", "", "...", ".hidden", "two\nlines", "x\u{378}", emoji, String(repeating: "漢", count: 300),
        String(repeating: "Long ", count: 90), String(repeating: "e\u{301}", count: 300),
      ] {
        for _ in 0..<2 {
          let file = try NewFile.write(Data(name.utf8), named: .plain(name), in: folder)
          #expect(file.deletingLastPathComponent().path == folder.path && !file.lastPathComponent.hasPrefix("."))
          #expect(file.pathExtension == "pdf" && contents(folder, file.lastPathComponent) == name)
        }
      }
      #expect(try names(in: folder).count == 20)
    }
  }

  @Test("Where nothing can be written nothing is left, and the reason names the file as the person knows it")
  func closedFolder() async throws {
    try await inFolder { folder in
      try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
      let error = #expect(throws: CocoaError.self) {
        try NewFile.write(Data("new".utf8), named: .plain("Lease"), in: folder)
      }
      #expect(error?.code == .fileWriteNoPermission)
      #expect(error?.localizedDescription.contains("Lease.pdf") == true, "\(error?.localizedDescription ?? "")")
      #expect(try names(in: folder).isEmpty)
    }
  }

  @Test("If the disk stops in the middle, no part of the file stays", arguments: [ENOSPC, EIO, EACCES])
  func stopped(problem: Int32) async throws {
    try await inFolder { folder in
      #expect(throws: CocoaError.self) {
        try NewFile.write(Data("new".utf8), named: .plain("Lease"), in: folder) { _, _ in problem }
      }
      let left = try names(in: folder)
      #expect(left.isEmpty)
    }
  }

  @Test("What an app that was stopped left behind goes the next time, and nothing else does")
  func leftovers() async throws {
    try await inFolder { folder in
      let old = Date(timeIntervalSinceNow: -7200)
      func put(_ name: String, _ date: Date) throws {
        let file = folder.appending(path: name)
        try Data("part".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
      }
      let (left, running) = (".margin-\(UUID().uuidString)", ".margin-\(UUID().uuidString)")
      try put(left, old)
      try put(running, .now)
      try put(".margin-notes", old)
      try put("Mine.pdf", old)
      _ = try NewFile.write(Data("new".utf8), named: .plain("Lease"), in: folder)
      #expect(try names(in: folder) == [running, ".margin-notes", "Lease.pdf", "Mine.pdf"].sorted())
    }
  }

  /// Another program, which takes a name as soon as it is free.
  private static func another(_ words: String, in folder: URL) -> URL {
    var count = 1
    while true {
      let place = folder.appending(path: count == 1 ? "Lease.pdf" : "Lease \(count).pdf")
      if (try? Data(words.utf8).write(to: place, options: .withoutOverwriting)) != nil { return place }
      count += 1
    }
  }

  // MARK: The folder itself

  @Test("A folder is found again after it was renamed or moved, and not in the Trash")
  func findingTheFolder() async throws {
    try await inFolder { place in
      let files = FileManager.default
      let folder = place.appending(path: "margin")
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      let kept = try #require(KeptFolder(folder))
      #expect(kept.name == "margin" && kept.parent == place.lastPathComponent)
      let same = try kept.use { $0.lastPathComponent }
      #expect(same.answer == "margin" && same.folder == kept)

      let moved = place.appending(path: "Papers/Finished")
      try files.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
      try files.moveItem(at: folder, to: moved)
      let found = try kept.use { try Data("x".utf8).write(to: $0.appending(path: "x")) }
      #expect(found.folder.name == "Finished" && found.folder.parent == "Papers")
      #expect(files.fileExists(atPath: moved.appending(path: "x").path))

      let trash = place.appending(path: ".Trash/Finished")
      try files.createDirectory(at: trash.deletingLastPathComponent(), withIntermediateDirectories: true)
      try files.moveItem(at: moved, to: trash)
      #expect(throws: KeptFolder.Gone.self) { try found.folder.use { _ in } }
      try files.removeItem(at: trash)
      #expect(throws: KeptFolder.Gone.self) { try found.folder.use { _ in } }
      // Something else has its name now.
      try Data("a file".utf8).write(to: moved)
      #expect(throws: KeptFolder.Gone.self) { try found.folder.use { _ in } }
    }
  }

  @Test("In a sandbox a folder is only kept with a permission that lasts")
  func permission() async throws {
    try await inFolder { folder in
      // These tests have neither a sandbox nor the right to such a permission.
      #expect(KeptFolder(folder, needsPermission: false) != nil)
      if (try? folder.bookmarkData(options: .withSecurityScope)) == nil {
        #expect(KeptFolder(folder, needsPermission: true) == nil)
      }
    }
  }
}
