import CoreGraphics
import Foundation

/// Makes a small picture of a page that is print, lines and flat colour, as most documents are.
///
/// Such a page needs few colours: its paper, its inks, and some steps between them for soft edges.
/// With at most 256 of them, or 16, it is a fraction of the size, with no loss of sharpness.
/// Colours that cover more than a thousandth of the page stay exactly what they were.
enum FewColours {
  /// Returns nil for a page that would look different, such as a photo, a scan or a soft shadow.
  ///
  /// `black` is written once more at the end, as a colour of its own, so that no rounding of
  /// colours can touch it.
  static func picture(of bitmap: CGContext, black: [PrintedPage.PixelArea]) -> CGImage? {
    guard let runs = Runs(bitmap), let palette = Palette(runs),
      !palette.wouldChange(runs, of: bitmap)
    else {
      return nil
    }
    let (width, height) = (bitmap.width, bitmap.height)
    // Two pixels fit in a byte if 16 colours are enough.
    var picture = Indexed(width: width, height: height, isPacked: palette.colours.count <= 16)
    for row in runs.rows {
      var column = 0
      for run in runs.all[row.runs] {
        picture.fill(
          column..<column + Int(run.length), inLine: row.line, with: palette.place(of: run.colour))
        column += Int(run.length)
      }
      picture.repeatLine(row.line, times: row.count)
    }
    for area in black {
      for row in area.rows {
        picture.fill(area.columns, inLine: height - 1 - row, with: Palette.black)
      }
    }
    return picture.image(colours: palette.colours)
  }
}

/// The pixels of a page as stretches of one colour, line by line from the top.
private struct Runs {
  struct Run {
    let length: Int32
    /// As it lies in memory: red first, then green and blue.
    let colour: UInt32
  }

  /// Lines that are followed by the same one again, such as the white between two lines of text,
  /// are kept once. `count` says how many there are.
  struct Row {
    let line: Int
    var count: Int
    let runs: Range<Int>
  }

  private(set) var all: [Run] = []
  private(set) var rows: [Row] = []
  let pixels: Int

  /// The most colour changes a page may have, for each pixel. A letter has about 5 in 100 and a
  /// page full of tiny print 16, and a photo more than 50.
  private static let mostEdges = 0.35

  /// Returns nil as soon as it is clear that this is a photo.
  init?(_ bitmap: CGContext) {
    guard let memory = bitmap.data else { return nil }
    let (width, height, rowBytes) = (bitmap.width, bitmap.height, bitmap.bytesPerRow)
    pixels = width * height
    var edges = 0
    for line in 0..<height {
      let row = memory + line * rowBytes
      if let last = rows.last, memcmp(memory + last.line * rowBytes, row, width * 4) == 0 {
        rows[rows.count - 1].count += 1
        edges += last.runs.count
        continue
      }
      let colours = row.assumingMemoryBound(to: UInt32.self)
      let first = all.count
      var column = 0
      while column < width {
        let start = column
        column += 1
        // Most of a page is white, so it looks for long stretches first.
        while column + 32 <= width, memcmp(colours + column - 1, colours + column, 128) == 0 {
          column += 32
        }
        while column < width, colours[column] == colours[start] { column += 1 }
        all.append(Run(length: Int32(column - start), colour: colours[start] & 0xFF_FFFF))
      }
      edges += all.count - first
      rows.append(Row(line: line, count: 1, runs: first..<all.count))
      if Double(edges) > Double(pixels) * Self.mostEdges + Double(height) { return nil }
    }
  }
}

/// The colours that stand for all the others on a page.
///
/// First come the ones that cover an area: paper, ink, tinted boxes. The others are the soft edges
/// of letters. Similar ones of those share a cell, 16 steps to each of red, green and blue, and the
/// most frequent stands for its cell. At an edge such a small step can't be seen.
private struct Palette {
  /// Its place in `colours`. It is for the black areas and is always pure black.
  static let black: UInt8 = 0
  private static let cells = 4096
  /// What counts as covering an area, as a part of the page, and in stretches this long.
  private static let leastArea = 0.001
  private static let leastStretch = 8
  /// The part of the page that may look different. With more it is a photo, or has one on it.
  private static let mostChanged = 0.005

  private(set) var colours: [UInt32] = [0]
  private var placesInCell: [[UInt8]] = Array(repeating: [], count: cells)

  /// Steps of 17, rounded, so that pure black and pure white are steps.
  private static func cell(_ colour: UInt32) -> Int {
    func step(_ value: UInt32) -> Int { (Int(value & 255) * 15 + 127) / 255 }
    return step(colour) | step(colour >> 8) << 4 | step(colour >> 16) << 8
  }

  init?(_ runs: Runs) {
    var areas: [UInt32: Int] = [:]
    var counts = [Int](repeating: 0, count: Self.cells)
    // For each cell, the colour that most pixels agree on, found by letting others vote it down.
    var leading = [UInt32](repeating: 0, count: Self.cells)
    var votes = [Int](repeating: 0, count: Self.cells)
    for row in runs.rows {
      for run in runs.all[row.runs] {
        let weight = Int(run.length) * row.count
        let cell = Self.cell(run.colour)
        counts[cell] += weight
        if run.length >= Self.leastStretch { areas[run.colour, default: 0] += weight }
        if leading[cell] == run.colour {
          votes[cell] += weight
        } else if votes[cell] >= weight {
          votes[cell] -= weight
        } else {
          (leading[cell], votes[cell]) = (run.colour, weight - votes[cell])
        }
      }
    }
    let flat = areas.filter { Double($0.value) >= Double(runs.pixels) * Self.leastArea }
      .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
    for (colour, _) in flat.prefix(128) { add(colour) }
    for cell in counts.indices where counts[cell] > 0 && placesInCell[cell].isEmpty {
      guard colours.count < 256 else { return nil }
      add(leading[cell])
    }
  }

  private mutating func add(_ colour: UInt32) {
    // Black ink can use the place of the black areas, and print then needs no more than 16.
    if colour == 0 { return placesInCell[Self.cell(colour)].append(Self.black) }
    placesInCell[Self.cell(colour)].append(UInt8(colours.count))
    colours.append(colour)
  }

  func place(of colour: UInt32) -> UInt8 {
    let places = placesInCell[Self.cell(colour)]
    guard places.count > 1 else { return places.first ?? Self.black }
    return places.min {
      Self.difference(colours[Int($0)], colour) < Self.difference(colours[Int($1)], colour)
    } ?? Self.black
  }

  /// Whether a part of the page that changes softly, such as a photo or a shadow, would turn into
  /// patches.
  func wouldChange(_ runs: Runs, of bitmap: CGContext) -> Bool {
    guard let memory = bitmap.data else { return true }
    func colour(_ column: Int, _ line: Int) -> UInt32 {
      memory.load(fromByteOffset: line * bitmap.bytesPerRow + column * 4, as: UInt32.self)
        & 0xFF_FFFF
    }
    var changed = 0
    for row in runs.rows {
      var before: UInt32?
      var (column, patch) = (0, 0)
      func finishPatch() {
        defer { patch = 0 }
        guard patch >= Self.leastStretch else { return }
        // A thin line has a soft edge as long as itself, but what is above that is different.
        let middle = column - patch / 2 - 1
        let isSoft =
          row.line > 0
          && Self.difference(colour(middle, row.line - 1), colour(middle, row.line)) <= 10
        changed += patch * (isSoft ? row.count : row.count - 1)
      }
      for run in runs.all[row.runs] {
        let isOff = Self.difference(run.colour, colours[Int(place(of: run.colour))]) > 3
        let goesOn = before.map { Self.difference($0, run.colour) <= 10 } ?? true
        if !isOff || !goesOn { finishPatch() }
        if isOff { patch += Int(run.length) }
        column += Int(run.length)
        before = run.colour
      }
      finishPatch()
    }
    return Double(changed) > Double(runs.pixels) * Self.mostChanged
  }

  /// Of red, green or blue, whichever is furthest apart.
  private static func difference(_ a: UInt32, _ b: UInt32) -> Int {
    if a == b { return 0 }
    return max(
      abs(Int(a & 255) - Int(b & 255)), abs(Int(a >> 8 & 255) - Int(b >> 8 & 255)),
      abs(Int(a >> 16 & 255) - Int(b >> 16 & 255)))
  }
}

/// A picture that holds places in a table of colours, with lines counted from the top.
private struct Indexed {
  let width: Int
  let height: Int
  let isPacked: Bool
  private let rowBytes: Int
  private var data: Data

  init(width: Int, height: Int, isPacked: Bool) {
    self.width = width
    self.height = height
    self.isPacked = isPacked
    rowBytes = isPacked ? (width + 1) / 2 : width
    data = Data(count: rowBytes * height)
  }

  mutating func fill(_ columns: Range<Int>, inLine line: Int, with place: UInt8) {
    guard !columns.isEmpty, columns.lowerBound >= 0, columns.upperBound <= width,
      (0..<height).contains(line)
    else { return }
    let start = line * rowBytes
    let isPacked = isPacked
    data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
      var (from, to) = (columns.lowerBound, columns.upperBound)
      guard let base = bytes.baseAddress, isPacked else {
        memset(bytes.baseAddress.map { $0 + start + from }, Int32(place), to - from)
        return
      }
      // The first pixel of a byte is in its upper half.
      if from % 2 == 1 {
        bytes[start + from / 2] = bytes[start + from / 2] & 0xF0 | place
        from += 1
      }
      if to % 2 == 1, to > from {
        bytes[start + to / 2] = bytes[start + to / 2] & 0x0F | place << 4
        to -= 1
      }
      if to > from { memset(base + start + from / 2, Int32(place << 4 | place), (to - from) / 2) }
    }
  }

  mutating func repeatLine(_ line: Int, times count: Int) {
    let rowBytes = rowBytes
    data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
      guard let base = bytes.baseAddress else { return }
      for copy in 1..<max(count, 1) {
        memcpy(base + (line + copy) * rowBytes, base + line * rowBytes, rowBytes)
      }
    }
  }

  func image(colours: [UInt32]) -> CGImage? {
    let table = colours.flatMap { colour in
      [0, 8, 16].map { UInt8(truncatingIfNeeded: colour >> UInt32($0)) }
    }
    guard
      let space = CGColorSpace(
        indexedBaseSpace: CGColorSpaceCreateDeviceRGB(), last: colours.count - 1,
        colorTable: table),
      let provider = CGDataProvider(data: data as CFData)
    else { return nil }
    let bits = isPacked ? 4 : 8
    return CGImage(
      width: width, height: height, bitsPerComponent: bits, bitsPerPixel: bits,
      bytesPerRow: rowBytes, space: space, bitmapInfo: [], provider: provider, decode: nil,
      shouldInterpolate: true, intent: .defaultIntent)
  }
}
