import Foundation
import MarginCore
import MarginUI

/// Several files that come into a folder of the person's together: all of them or none.
///
/// They are written into a folder of their own in there first, where nobody sees them. So a disk that is full or a
/// folder that can't be written to is noticed before anything has a name, and the rest is only giving names.
struct NewFiles {
  /// Some of them have their names already and couldn't be taken away again.
  struct SomeAreThere: LocalizedError {
    let files: [URL]
    let folder: URL
    let why: any Error

    var errorDescription: String? {
      let names = files.map(\.lastPathComponent)
      return Words.current.splitting.someAreThere(names, folder.lastPathComponent) + " " + why.localizedDescription
    }
  }

  /// What is to be done with a name that is there already. Nothing is ever written over.
  enum Taken {
    /// The file gets a number.
    case counts
    /// Nothing is written at all.
    case stops
  }

  let folder: URL
  private let hidden: URL
  /// The folder wasn't there, and goes again if nothing comes into it.
  private let isNew: Bool
  private var names: [String] = []

  /// - Parameter folder: The one that they go into. It is made if it isn't there.
  init(in folder: URL) throws {
    SilentDisk.isAsked(folder)
    let files = FileManager.default
    var isFolder: ObjCBool = false
    isNew = !files.fileExists(atPath: folder.path, isDirectory: &isFolder)
    guard isNew || isFolder.boolValue else { throw CocoaError(.fileWriteFileExists) }
    self.folder = folder
    hidden = folder.appending(path: ".margin-\(UUID().uuidString)", directoryHint: .isDirectory)
    do {
      try Self.calling(it: folder) { [hidden] in
        try files.createDirectory(at: hidden, withIntermediateDirectories: true)
      }
    } catch {
      if isNew { Self.deleteIfEmpty(folder) }
      throw error
    }
  }

  mutating func add(_ data: Data, named name: String) throws {
    let place = hidden.appending(path: String(names.count))
    try Self.calling(it: folder.appending(path: name)) { try data.write(to: place, options: .withoutOverwriting) }
    names.append(name)
  }

  /// The same for one that was made elsewhere, which is taken from there.
  mutating func add(_ made: URL, named name: String) throws {
    let place = hidden.appending(path: String(names.count))
    try Self.calling(it: folder.appending(path: name)) { try FileManager.default.moveItem(at: made, to: place) }
    names.append(name)
  }

  /// Gives them their names. If that fails, those that have theirs already are taken back.
  func finish(ifTaken: Taken, _ move: (URL, URL) throws -> Void = FileManager.default.moveItem(at:to:)) throws {
    let files = FileManager.default
    var there: [URL] = []
    do {
      for (number, name) in names.enumerated() {
        var place = folder.appending(path: name)
        if ifTaken == .counts {
          var count = 2
          while files.fileExists(atPath: place.path), count < 1_000 {
            place = folder.appending(path: Self.name(name, counted: count))
            count += 1
          }
        }
        // It fails if something lies there.
        let made = hidden.appending(path: String(number))
        try Self.calling(it: place) { try move(made, place) }
        there.append(place)
      }
    } catch {
      let left = there.filter { file in
        do { try files.removeItem(at: file) } catch { return files.fileExists(atPath: file.path) }
        return false
      }
      if !left.isEmpty { throw SomeAreThere(files: left, folder: folder, why: error) }
      throw error
    }
    try? files.removeItem(at: hidden)
  }

  /// Takes away whatever didn't get a name, also after `finish` has failed.
  func giveUp() {
    try? FileManager.default.removeItem(at: hidden)
    if isNew { Self.deleteIfEmpty(folder) }
  }

  /// What goes wrong is said with the name that the person knows, and not with ours.
  private static func calling(it file: URL, _ work: () throws -> Void) throws {
    do { try work() } catch let error as CocoaError {
      throw CocoaError(error.code, userInfo: [NSFilePathErrorKey: file.path, NSUnderlyingErrorKey: error])
    }
  }

  private static func name(_ name: String, counted number: Int) -> String {
    let name = name as NSString
    return Outbox.fileName(for: name.deletingPathExtension, ending: " \(number)")
  }

  /// Something may have come into it meanwhile.
  private static func deleteIfEmpty(_ folder: URL) { rmdir(folder.path) }
}
