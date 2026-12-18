import Compression
import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

// What a curious recipient could do with an exported file.

/// Whether `marker` is anywhere in the file: in plain bytes, in any compressed part, in the usual
/// text encodings, or written as hex digits.
func contains(_ marker: String, in pdf: Data) throws -> Bool {
  let hex = marker.utf8.map { String($0, radix: 16) }.joined()
  let forms = [
    Data(marker.utf8), try #require(marker.data(using: .utf16BigEndian)),
    try #require(marker.data(using: .utf16LittleEndian)), Data(hex.utf8),
    Data(hex.uppercased().utf8),
  ]
  return expanded(pdf).contains { part in forms.contains { part.firstRange(of: $0) != nil } }
}

func survivors(_ markers: [String], in pdf: Data) throws -> [String] {
  try markers.filter { try contains($0, in: pdf) }
}

/// The file's bytes, followed by everything in it that can be decompressed. This looks at the
/// bytes and not the object tree, so parts nothing refers to are found too.
func expanded(_ pdf: Data) -> [Data] {
  var parts = [pdf]
  var rest = pdf[...]
  while let keyword = rest.firstRange(of: Data("stream".utf8)) {
    rest = rest[keyword.upperBound...]
    let body = rest.drop { $0 == 13 || $0 == 10 }
    let inflated = inflate(body)
    if !inflated.isEmpty { parts.append(inflated) }
  }
  return parts
}

private func inflate(_ body: Data) -> Data {
  // The two bytes in front are zlib's header, which the decoder doesn't expect.
  var input = Data(body.dropFirst(2))
  var output = Data()
  let filter = try? InputFilter(.decompress, using: .zlib) { count -> Data? in
    defer { input = Data(input.dropFirst(count)) }
    return input.isEmpty ? nil : Data(input.prefix(count))
  }
  while let part = try? filter?.readData(ofLength: 65_536), !part.isEmpty { output += part }
  return output
}

func text(of pdf: Data) throws -> String { try #require(PDFDocument(data: pdf)).string ?? "" }

struct Pixels {
  let width: Int
  let height: Int
  private let bytes: [UInt8]
  private let stride: Int
  private let step: Int

  /// The picture stored in the file itself, not a rendering of it.
  init(storedOn number: Int, of pdf: Data) throws {
    let provider = try #require(CGDataProvider(data: pdf as CFData))
    // Kept in a constant: the dictionaries below point into it and don't keep it alive.
    let document = try #require(CGPDFDocument(provider))
    defer { withExtendedLifetime(document) {} }
    let page = try #require(document.page(at: number)?.dictionary)
    var resources: CGPDFDictionaryRef?
    var objects: CGPDFDictionaryRef?
    try #require(CGPDFDictionaryGetDictionary(page, "Resources", &resources))
    try #require(CGPDFDictionaryGetDictionary(try #require(resources), "XObject", &objects))
    let pictures = try #require(objects)
    try #require(CGPDFDictionaryGetCount(pictures) == 1)
    var stream: CGPDFStreamRef?
    CGPDFDictionaryApplyBlock(
      pictures,
      { _, object, _ in
        CGPDFObjectGetValue(object, .stream, &stream)
        return true
      }, nil)
    let picture = try #require(stream)
    let facts = try #require(CGPDFStreamGetDictionary(picture))
    var (width, height): (CGPDFInteger, CGPDFInteger) = (0, 0)
    try #require(CGPDFDictionaryGetInteger(facts, "Width", &width))
    try #require(CGPDFDictionaryGetInteger(facts, "Height", &height))
    var format = CGPDFDataFormat.raw
    let data = try #require(CGPDFStreamCopyData(picture, &format)) as Data
    try #require(format == .raw && data.count == width * height * 3)
    self.width = width
    self.height = height
    bytes = [UInt8](data)
    stride = width * 3
    step = 3
  }

  init(width: Int, height: Int, drawing: (CGContext) -> Void) throws {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    drawing(context)
    self.width = width
    self.height = height
    stride = width * 4
    step = 4
    let memory = try #require(context.data)
    bytes = [UInt8](UnsafeRawBufferPointer(start: memory, count: stride * height))
  }

  /// Counted from the bottom left, like the page.
  subscript(column: Int, row: Int) -> [UInt8] {
    let start = (height - 1 - row) * stride + column * step
    return Array(bytes[start..<start + 3])
  }

  func isBlack(_ column: Int, _ row: Int) -> Bool {
    let start = (height - 1 - row) * stride + column * step
    return bytes[start] | bytes[start + 1] | bytes[start + 2] == 0
  }

  /// How many pixels are visibly different in the two.
  func differences(from other: Pixels, tolerance: Int = 40) -> Int {
    guard width == other.width, height == other.height else { return .max }
    return (0..<height).reduce(0) { total, row in
      total
        + (0..<width).count { column in
          zip(self[column, row], other[column, row]).contains {
            abs(Int($0) - Int($1)) > tolerance
          }
        }
    }
  }
}

/// A folder of its own for one test, removed with it.
final class TemporaryFolder {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory
      .appending(path: "margin-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  func write(_ data: Data, as name: String = "source.pdf") throws -> URL {
    let file = url.appending(path: name)
    try data.write(to: file)
    return file
  }

  func open(_ data: Data, as name: String = "source.pdf") throws -> SourceFile {
    try SourceFile(opening: write(data, as: name))
  }

  var names: [String] {
    get throws { try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }
  }
}
