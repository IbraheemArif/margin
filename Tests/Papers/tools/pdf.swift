// pdf text <file> | pdf png <file> <folder> <dpi> | pdf ocr <file>
import AppKit
import PDFKit
import Vision

struct Failed: Error { var what: String }

func need<Value>(_ value: Value?, _ what: String) throws -> Value {
  guard let value else { throw Failed(what: what) }
  return value
}

func picture(_ page: PDFPage, _ dpi: CGFloat) throws -> CGImage {
  let (box, scale) = (page.bounds(for: .mediaBox), dpi / 72)
  let context = try need(
    CGContext(
      data: nil, width: Int((box.width * scale).rounded()), height: Int((box.height * scale).rounded()),
      bitsPerComponent: 8, bytesPerRow: 0, space: need(CGColorSpace(name: CGColorSpace.sRGB), "colours"),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), "a picture")
  context.setFillColor(.white)
  context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
  context.scaleBy(x: scale, y: scale)
  page.draw(with: .mediaBox, to: context)
  return try need(context.makeImage(), "a picture")
}

func say(_ pages: [String]) throws {
  print(String(decoding: try JSONSerialization.data(withJSONObject: pages), as: UTF8.self))
}

let arguments = CommandLine.arguments
let file = URL(fileURLWithPath: arguments[2])
let document = try need(PDFDocument(url: file), "a PDF")
let pages = (0..<document.pageCount).compactMap(document.page)
switch arguments[1] {
case "text": try say(pages.map { $0.string ?? "" })
case "png":
  let stem = file.deletingPathExtension().lastPathComponent
  let dpi = try need(Double(arguments[4]), "a number of dots")
  for (index, page) in pages.enumerated() {
    let png = NSBitmapImageRep(cgImage: try picture(page, dpi)).representation(using: .png, properties: [:])
    try need(png, "a picture").write(to: URL(fileURLWithPath: "\(arguments[3])/\(stem)-\(index + 1).png"))
  }
case "ocr":
  try say(
    pages.map { page in
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = false
      request.recognitionLanguages = ["en-US", "de-DE", "fr-FR"]
      try VNImageRequestHandler(cgImage: picture(page, 200)).perform([request])
      return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    })
default: throw Failed(what: "text, png or ocr")
}
