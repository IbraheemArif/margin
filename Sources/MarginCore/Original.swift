import Foundation

/// A file that was opened or added, and must never be written to.
///
/// It can be kept with the work, so that this is still so in a later sitting. By then the file may have
/// another name, lie elsewhere or have been changed.
public struct Original: Sendable {
  public let url: URL
  /// The picture that was made of it, if it is a photo among the pages.
  public let picture: ContentDigest?
  /// Which file it was when it was opened. Nil if that was in an earlier sitting, or if there was none.
  let identity: FileIdentity?
  /// The same in a form that is true for longer.
  private let number: FileNumber?
  /// What was in it.
  fileprivate let contents: Contents?

  fileprivate struct Contents: Equatable {
    let digest: ContentDigest
    let bytes: Int
  }

  public init(_ url: URL) { self.init(url, holding: nil, of: 0) }

  init(_ url: URL, holding digest: ContentDigest?, of bytes: Int) {
    self.init(url, digest.map { Contents(digest: $0, bytes: bytes) }, picture: nil)
  }

  /// - Parameter data: Everything in the file of the photo. The picture made of it holds something else.
  public init(_ url: URL, holding data: Data, shownAs picture: PagePicture) {
    self.init(
      url, Contents(digest: ContentDigest(of: data), bytes: data.count), picture: picture.digest)
  }

  private init(_ url: URL, _ contents: Contents?, picture: ContentDigest?) {
    (self.url, self.contents, self.picture) = (url, contents, picture)
    identity = FileIdentity(url)
    number = FileNumber(url)
  }

  /// Older work only says where the file was. If one is there, it is taken for that one.
  var identified: Original { number == nil && contents == nil ? Original(url) : self }

  /// Whether `destination` is this file, by whatever name it goes.
  func isSameFile(as destination: URL) -> Bool {
    // The path is compared as well, because the original may have been moved or deleted since.
    if url.standardizedFileURL.resolvingSymlinksInPath().path
      == destination.standardizedFileURL.resolvingSymlinksInPath().path
    {
      return true
    }
    // Another app may have replaced the file since it was opened, which gives it a new identity.
    if let target = FileIdentity(destination), target == identity || target == FileIdentity(url) {
      return true
    }
    if let number, number == FileNumber(destination) { return true }
    // Some disks have no such numbers, and older work didn't note them. Then what is in it says it.
    return identity == nil && contents.map { $0 == Contents(destination, if: $0.bytes) } == true
  }
}

extension Original.Contents {
  /// Nil without reading it if it has another size.
  fileprivate init?(_ url: URL, if bytes: Int) {
    let url = url.resolvingSymlinksInPath()
    guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == bytes,
      let data = try? Data(contentsOf: url)
    else { return nil }
    self.init(digest: ContentDigest(of: data), bytes: data.count)
  }
}

extension Original: Equatable {
  /// Which file it is to the system only counts while the Mac runs, so it makes no difference.
  public static func == (a: Original, b: Original) -> Bool {
    a.url.path == b.url.path && a.picture == b.picture && a.number == b.number
      && a.contents == b.contents
  }
}

extension Original: Codable {
  private enum Keys: String, CodingKey { case path, volume, number, digest, bytes, picture }

  /// For work that says only where the file was.
  public init?(path: String) {
    guard path.hasPrefix("/"), path.utf8.count <= PATH_MAX else { return nil }
    url = URL(filePath: path)
    (identity, number, contents, picture) = (nil, nil, nil, nil)
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: Keys.self)
    guard let place = Original(path: try values.decode(String.self, forKey: .path)) else {
      throw Problem.savedWorkDamaged
    }
    url = place.url
    identity = nil
    picture = try values.decodeIfPresent(ContentDigest.self, forKey: .picture)
    if let volume = try values.decodeIfPresent(String.self, forKey: .volume),
      let file = try values.decodeIfPresent(UInt64.self, forKey: .number)
    {
      number = FileNumber(volume: volume, file: file)
    } else {
      number = nil
    }
    if let digest = try values.decodeIfPresent(ContentDigest.self, forKey: .digest),
      let bytes = try values.decodeIfPresent(Int.self, forKey: .bytes)
    {
      contents = Contents(digest: digest, bytes: bytes)
    } else {
      contents = nil
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: Keys.self)
    try values.encode(url.path, forKey: .path)
    try values.encodeIfPresent(number?.volume, forKey: .volume)
    try values.encodeIfPresent(number?.file, forKey: .number)
    try values.encodeIfPresent(contents?.digest, forKey: .digest)
    try values.encodeIfPresent(contents?.bytes, forKey: .bytes)
    try values.encodeIfPresent(picture, forKey: .picture)
  }
}

/// The file itself rather than its name, so links and different capitals can't hide a match. Disks get
/// other numbers each time the Mac is started.
struct FileIdentity: Equatable {
  private let device: dev_t
  private let inode: ino_t

  init?(_ url: URL) {
    var facts = stat()
    guard stat(url.path, &facts) == 0 else { return nil }
    device = facts.st_dev
    inode = facts.st_ino
  }
}

/// The same with a number of the disk that never changes. Nil where a disk uses the numbers of its files
/// again for others.
struct FileNumber: Equatable {
  let volume: String
  let file: UInt64

  init(volume: String, file: UInt64) { (self.volume, self.file) = (volume, file) }

  init?(_ url: URL) {
    var url = url.resolvingSymlinksInPath()
    url.removeAllCachedResourceValues()
    let facts = try? url.resourceValues(forKeys: [
      .volumeUUIDStringKey, .volumeSupportsPersistentIDsKey, .fileIdentifierKey,
    ])
    guard facts?.volumeSupportsPersistentIDs == true, let volume = facts?.volumeUUIDString,
      let file = facts?.fileIdentifier
    else { return nil }
    self.init(volume: volume, file: file)
  }
}
