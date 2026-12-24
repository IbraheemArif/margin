import CoreGraphics
import CoreText
import Foundation
import MarginCore

// How large copies get, how long they take and how much memory they need, on made-up documents.
// Use: swift run -c release export-check --measure <folder for the copies>

func measure(into folder: URL) throws {
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  print("                                       time                memory")
  print("document                        pages  export      look    export      look      size")
  try measure("letter", Papers.pages(2), in: folder)
  try measure("letter, signed", Papers.pages(2), isSigned: true, in: folder)
  try measure("small print", Papers.pages(2, size: 7), in: folder)
  try measure("scan of a letter", Papers.scan(2), in: folder)
  try measure("200 pages", Papers.pages(200), in: folder)
  try measure("200 pages, nothing black", Papers.pages(200), isBlackedOut: false, in: folder)
}

private func measure(
  _ name: String, _ document: Data, isBlackedOut: Bool = true, isSigned: Bool = false,
  in folder: URL
) throws {
  let file = folder.appending(path: name + " - source.pdf")
  try document.write(to: file)
  defer { try? FileManager.default.removeItem(at: file) }
  var packet = Packet(try SourceFile(opening: file))
  if isBlackedOut {
    let area = CGRect(x: 100, y: 500, width: 150, height: 14)
    try packet.add(.blackout(area), to: packet.pages[0].id)
  }
  let points = (0...60).map { step -> Signature.Point in
    let t = CGFloat(step) / 60
    return Signature.Point(x: 120 * t, y: 14 * sin(t * 20), width: 1.6 + sin(t * 9) * 0.8)
  }
  if isSigned, let signature = Signature([points]) {
    try packet.add(
      .signature(signature, on: CGPoint(x: 80, y: 80), height: 28), to: packet.pages[1].id)
  }

  let before = memory()
  var (most, mostInLook) = (before, before)
  let clock = ContinuousClock()
  var copy = Data()
  let export = try clock.measure {
    copy = try Export.data(for: packet.pages) { _ in most = max(most, memory()) }
  }
  let look = try clock.measure {
    _ = try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet))) { _ in
      mostInLook = max(mostInLook, memory())
    }
  }
  try copy.write(to: folder.appending(path: name + ".pdf"))
  func padded(_ text: String, _ width: Int) -> String {
    String(repeating: " ", count: max(width - text.count, 1)) + text
  }
  print(
    name + padded("\(packet.pages.count)", 37 - name.count)
      + padded(seconds(export), 8) + padded(seconds(look), 10)
      + padded("\((most - before) / 1_000_000) MB", 10)
      + padded("\((mostInLook - before) / 1_000_000) MB", 10)
      + padded("\(copy.count / 1000) KB", 10))
}

private func seconds(_ duration: Duration) -> String {
  duration.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 2)))
}

/// What the app would show as its memory in Activity Monitor, in bytes.
private func memory() -> Int {
  var facts = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout.size(ofValue: facts) / MemoryLayout<integer_t>.size)
  let result = withUnsafeMutablePointer(to: &facts) { facts in
    facts.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return result == KERN_SUCCESS ? Int(facts.phys_footprint) : 0
}

/// Documents that look like everyday ones and say nothing.
private enum Papers {
  private static let words = """
    the tenant agrees to pay the sum of one thousand two hundred dollars on the first day of each \
    month and to keep the premises in good repair except for ordinary wear while the landlord \
    shall provide notice in writing before entering
    """.split(separator: " ")

  static func pages(_ count: Int, size: CGFloat = 10.5) -> Data {
    pdf(count) { context, page in write(page, size: size, in: context) }
  }

  /// A letter as a scanner sees it: a picture with grain, a little crooked and not quite white.
  static func scan(_ count: Int) -> Data {
    pdf(count) { context, page in
      guard
        let paper = CGContext(
          data: nil, width: 1700, height: 2200, bitsPerComponent: 8, bytesPerRow: 1700,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return }
      paper.setFillColor(CGColor(gray: 0.94, alpha: 1))
      paper.fill(CGRect(x: 0, y: 0, width: 1700, height: 2200))
      paper.scaleBy(x: 1700 / 612, y: 2200 / 792)
      paper.rotate(by: 0.01)
      write(page, size: 10.5, in: paper)
      if let memory = paper.data?.assumingMemoryBound(to: UInt8.self) {
        var state: UInt64 = 42
        for index in 0..<1700 * 2200 {
          state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
          let grain = Int(state >> 60) - 8
          memory[index] = UInt8(min(max(Int(memory[index]) + grain, 0), 255))
        }
      }
      if let picture = paper.makeImage() {
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 612, height: 792))
      }
    }
  }

  private static func pdf(_ count: Int, _ draw: (CGContext, Int) -> Void) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data),
      let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    for page in 0..<count {
      context.beginPDFPage(nil)
      draw(context, page)
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  private static func write(_ page: Int, size: CGFloat, in context: CGContext) {
    var text = "Page \(page + 1). "
    var next = page * 7
    while CGFloat(text.count) < 42_000 / size {
      text += words[(next * 17 + next / 5) % words.count] + (next % 13 == 0 ? ". " : " ")
      next += 1
    }
    guard
      let letter = CFAttributedStringCreate(
        nil, text as CFString,
        [kCTFontAttributeName: CTFontCreateWithName("Times-Roman" as CFString, size, nil)]
          as CFDictionary)
    else { return }
    let path = CGPath(rect: CGRect(x: 72, y: 110, width: 468, height: 610), transform: nil)
    context.textMatrix = .identity
    CTFrameDraw(
      CTFramesetterCreateFrame(
        CTFramesetterCreateWithAttributedString(letter), CFRange(), path, nil),
      context)
  }
}
