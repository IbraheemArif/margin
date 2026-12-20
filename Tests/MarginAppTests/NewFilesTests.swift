import Foundation
import Testing

@testable import MarginApp

/// Files that come into a folder together.
@Suite("New files in a folder")
struct NewFilesTests {
  private struct Stopped: Error {}

  private func inFolder(_ work: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "new-files-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try work(folder)
  }

  private func names(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
  }

  @Test("If one can't get its name, none of them stays, and what was there before isn't touched")
  func allOrNothing() throws {
    try inFolder { folder in
      try Data("mine".utf8).write(to: folder.appending(path: "A.pdf"))
      var new = try NewFiles(in: folder)
      for name in ["A.pdf", "B.pdf", "C.pdf"] { try new.add(Data(name.utf8), named: name) }
      var count = 0
      #expect(throws: Stopped.self) {
        try new.finish(ifTaken: .counts) { from, to in
          count += 1
          if count == 3 { throw Stopped() }
          try FileManager.default.moveItem(at: from, to: to)
        }
      }
      new.giveUp()
      #expect(try names(in: folder) == ["A.pdf"])
      #expect(try Data(contentsOf: folder.appending(path: "A.pdf")) == Data("mine".utf8))
    }
  }

  @Test("A name that is taken gets a number, and a folder that was made for nothing goes again")
  func namesAndFolders() throws {
    try inFolder { folder in
      let parts = folder.appending(path: "Parts")
      for expected in [["A.pdf"], ["A 2.pdf", "A.pdf"]] {
        var new = try NewFiles(in: parts)
        try new.add(Data("a".utf8), named: "A.pdf")
        try new.finish(ifTaken: .counts)
        new.giveUp()
        #expect(try names(in: parts) == expected)
      }
      let other = folder.appending(path: "Other")
      let none = try NewFiles(in: other)
      none.giveUp()
      #expect(try names(in: folder) == ["Parts"])
    }
  }

  @Test("What can't be taken back is named, with the folder it is in")
  func someAreThere() throws {
    try inFolder { folder in
      var new = try NewFiles(in: folder)
      for name in ["A.pdf", "B.pdf"] { try new.add(Data(name.utf8), named: name) }
      var said = ""
      do {
        try new.finish(ifTaken: .counts) { from, to in
          if to.lastPathComponent == "B.pdf" {
            // From here on nothing in the folder can be changed.
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
            throw CocoaError(.fileWriteOutOfSpace)
          }
          try FileManager.default.moveItem(at: from, to: to)
        }
      } catch { said = error.localizedDescription }
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
      #expect(said.hasPrefix("“A.pdf” is in the folder “\(folder.lastPathComponent)” all the same. "), "\(said)")
      #expect(!said.contains(".margin-"), "\(said)")
      new.giveUp()
      #expect(try names(in: folder) == ["A.pdf"])
    }
  }

  @Test("Why nothing can be written is said with the name of the folder that was chosen")
  func withoutRights() throws {
    try inFolder { folder in
      try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
      defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
      do {
        _ = try NewFiles(in: folder)
        #expect(Bool(false), "it could be written")
      } catch {
        #expect(error.localizedDescription.contains(folder.lastPathComponent), "\(error.localizedDescription)")
        #expect(!error.localizedDescription.contains(".margin-"))
      }
    }
  }
}
