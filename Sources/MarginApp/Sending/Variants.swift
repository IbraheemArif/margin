import AppKit
import ImageIO
import MarginCore
import PDFKit
import Quartz
import UniformTypeIdentifiers

/// What a copy is saved as. All of these are made from the copy that was looked at, and never from the document.
struct SaveChoice: Equatable, Sendable {
  enum Format: String, CaseIterable, Sendable {
    case pdf, png, jpeg, heic

    var type: UTType {
      switch self {
      case .pdf: .pdf
      case .png: .png
      case .jpeg: .jpeg
      case .heic: .heic
      }
    }
  }

  /// How far the pictures in it are made smaller. Words and lines stay as they are.
  enum Size: String, CaseIterable, Sendable { case whole, smaller, smallest }

  var format = Format.pdf
  var size = Size.whole
  /// Whoever opens the file needs it. Empty for none. It is kept nowhere.
  var password = ""
  /// Pixels for an inch of the page, for pictures.
  var sharpness: CGFloat = 200

  /// Several pictures go into a folder.
  func isFolder(for pages: Int) -> Bool { format != .pdf && pages > 1 }
}

extension CheckedCopy {
  /// The same copy with smaller pictures. Nil if that isn't smaller, or if anything else in it would change.
  func made(_ size: SaveChoice.Size) -> Data? {
    let (sharpness, quality): (Int, Double)
    switch size {
    case .whole: return data
    case .smaller: (sharpness, quality) = (150, 0.5)
    case .smallest: (sharpness, quality) = (100, 0.3)
    }
    let settings: [String: Any] = [
      "Compression Quality": quality, "ImageCompression": "ImageJPEGCompress",
      "ImageScaleSettings": ["ImageResolution": sharpness, "ImageScaleInterpolate": true],
    ]
    let properties: [String: Any] = [
      "Name": "Smaller", "FilterType": 1, "Domains": ["Applications": true],
      "FilterData": ["ColorSettings": ["ImageSettings": settings]],
    ]
    guard let filter = QuartzFilter(properties: properties), let before = PDFDocument(data: data),
      let small = before.dataRepresentation(options: ["QuartzFilter": filter]),
      // Less than a tenth isn't worth losing anything for.
      small.count < data.count * 9 / 10, let after = PDFDocument(data: small), after.pageCount == before.pageCount,
      after.string == before.string
    else { return nil }
    return small
  }

  /// Closed with a password. Nobody else can open it, and neither can the app without being told.
  static func closed(_ data: Data, with password: String) throws -> Data {
    // The one for changing it is nobody's business. Without one of its own, the same word would do for both.
    let owner = (0..<4).map { _ in UUID().uuidString }.joined()
    guard let document = PDFDocument(data: data),
      let closed = document.dataRepresentation(options: [
        PDFDocumentWriteOption.userPasswordOption: password, PDFDocumentWriteOption.ownerPasswordOption: owner,
      ]), let read = PDFDocument(data: closed), read.isLocked, read.unlock(withPassword: password),
      read.pageCount == document.pageCount
    else { throw Problem.copyFailed }
    return closed
  }

  /// The PDF as it was asked for.
  func pdf(_ choice: SaveChoice) throws -> Data {
    let data = made(choice.size) ?? data
    return choice.password.isEmpty ? data : try Self.closed(data, with: choice.password)
  }

  /// One picture for each page: in this file if there is only one, and otherwise in a folder of that name.
  func writePictures(_ choice: SaveChoice, to place: URL, by outbox: URL = Outbox.root) throws {
    guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else {
      throw Problem.copyFailed
    }
    let count = document.numberOfPages
    // A folder has no ending, so a full stop in its name is part of it.
    let name = choice.isFolder(for: count) ? place.lastPathComponent : place.deletingPathExtension().lastPathComponent
    let ending = choice.format.type.preferredFilenameExtension ?? choice.format.rawValue
    if count == 1 {
      guard let page = document.page(at: 1) else { throw Problem.pageFailed(1) }
      return try Self.picture(of: page, choice, number: 1).write(to: place, options: .atomic)
    }
    // Made elsewhere first, so that there is never half a folder. Nobody can look in there, and if the app is stopped
    // in the middle, it is deleted the next time.
    let files = FileManager.default
    let folder = try Outbox.newFolder(in: outbox)
    defer { try? files.removeItem(at: folder) }
    var made: [URL] = []
    let digits = String(count).count
    for number in 1...count {
      try autoreleasepool {
        guard let page = document.page(at: number) else { throw Problem.pageFailed(number) }
        let padded = String(repeating: "0", count: digits - String(number).count) + String(number)
        made.append(folder.appending(path: "\(name) \(padded).\(ending)"))
        try Self.picture(of: page, choice, number: number).write(to: made[number - 1])
      }
    }
    var isFolder: ObjCBool = false
    // The Mac has asked whether a file of that name may go, but only for these.
    let old = folder.appending(path: "Old")
    let isReplacing = files.fileExists(atPath: place.path, isDirectory: &isFolder) && !isFolder.boolValue
    if isReplacing { try files.moveItem(at: place, to: old) }
    do { try Self.put(made, in: place) } catch {
      if isReplacing { try? files.moveItem(at: old, to: place) }
      throw error
    }
  }

  /// A folder is never replaced, because nobody knows what else is in it. The pictures join it, and nothing that is
  /// there is written over.
  private static func put(_ made: [URL], in place: URL) throws {
    var new = try NewFiles(in: place)
    defer { new.giveUp() }
    for file in made { try new.add(file, named: file.lastPathComponent) }
    try new.finish(ifTaken: .stops)
  }

  private static func picture(of page: CGPDFPage, _ choice: SaveChoice, number: Int) throws -> Data {
    let box = page.getBoxRect(.cropBox)
    let scale = min(choice.sharpness / 72, 12_000 / max(box.width, box.height, 1))
    let (width, height) = (Int((box.width * scale).rounded()), Int((box.height * scale).rounded()))
    let data = NSMutableData()
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
      let file = CGImageDestinationCreateWithData(data, choice.format.type.identifier as CFString, 1, nil)
    else { throw Problem.pageFailed(number) }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.interpolationQuality = .high
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -box.minX, y: -box.minY)
    context.drawPDFPage(page)
    guard let picture = context.makeImage() else { throw Problem.pageFailed(number) }
    let dots = choice.format == .pdf ? 72 : 72 * scale
    let facts: [CFString: Any] = [
      kCGImageDestinationLossyCompressionQuality: 0.85, kCGImagePropertyDPIWidth: dots, kCGImagePropertyDPIHeight: dots,
    ]
    CGImageDestinationAddImage(file, picture, facts as CFDictionary)
    guard CGImageDestinationFinalize(file) else { throw Problem.pageFailed(number) }
    return data as Data
  }
}
