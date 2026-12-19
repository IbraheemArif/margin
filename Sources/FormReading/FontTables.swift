import CoreGraphics
import Foundation

// The tables of a font that say how wide its letters are and what they mean. A line of one can stand for
// millions of letters, and the system writes out all of them.
extension DrawingReader {
  /// Adds the work in the tables of a font. Returns the most characters that one letter stands for.
  func addTables(of font: CGPDFDictionaryRef, parts: [CGPDFDictionaryRef]) -> Int {
    for part in parts {
      for key in ["W", "W2"] {
        if let widths = PDFValue.array(key, in: part) { effort.add(Self.letters(in: widths) * 8) }
      }
    }
    let tables = ["ToUnicode", "Encoding"].compactMap { PDFValue.stream($0, in: font) }
    return tables.reduce(1) { longest, table in max(longest, addTable(table, depth: 0)) }
  }

  private func addTable(_ stream: CGPDFStreamRef, depth: Int) -> Int {
    guard let data = unpacked(stream), depth < 4 else {
      refuse()
      return 1
    }
    var table = LetterTable()
    table.read(data)
    effort.add(Double(data.count) * 20 + table.letters * 8)
    let base = CGPDFStreamGetDictionary(stream).flatMap { PDFValue.stream("UseCMap", in: $0) }
    return max(table.longest, base.map { addTable($0, depth: depth + 1) } ?? 1)
  }

  /// `[10 [500 600] 20 90 500]` gives widths for 10 and 11, and for everything from 20 to 90.
  private static func letters(in widths: CGPDFArrayRef) -> Double {
    var sum = 0.0
    var index = 0
    let count = CGPDFArrayGetCount(widths)
    while index < count {
      var first: CGPDFReal = 0
      var last: CGPDFReal = 0
      var several: CGPDFArrayRef?
      if CGPDFArrayGetArray(widths, index + 1, &several), let several {
        sum += Double(CGPDFArrayGetCount(several)) + 1
        index += 2
      } else {
        if CGPDFArrayGetNumber(widths, index, &first), CGPDFArrayGetNumber(widths, index + 1, &last) {
          sum += max(0, last - first) + 1
        }
        index += 3
      }
    }
    return sum
  }
}

/// Goes through a table that gives letters their meaning and counts how many it covers.
struct LetterTable {
  private(set) var letters = 0.0
  /// The most characters that one letter stands for.
  private(set) var longest = 1

  private enum Section {
    case none, ranges, single
  }

  mutating func read(_ data: Data) {
    var section = Section.none
    var place = 0
    var first = 0.0
    var isInList = false
    data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      var index = 0
      while index < bytes.count {
        let byte = bytes[index]
        index += 1
        switch byte {
        case UInt8(ascii: "<"):
          var value = 0.0
          var digits = 0
          while index < bytes.count, bytes[index] != UInt8(ascii: ">") {
            if let digit = Character(UnicodeScalar(bytes[index])).hexDigitValue {
              value = min(1e18, value * 16 + Double(digit))
              digits += 1
            }
            index += 1
          }
          index += 1
          if isInList || section == .ranges && place == 2 || section == .single && place == 1 {
            longest = max(longest, digits / 4)
          } else if section == .ranges, place == 0 {
            first = value
          } else if section == .ranges {
            letters += max(0, value - first) + 1
          }
          if !isInList { place = section == .ranges ? (place + 1) % 3 : (place + 1) % 2 }
        case UInt8(ascii: "["): isInList = true
        case UInt8(ascii: "]"):
          isInList = false
          place = 0
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
          while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
          // `<00> <ff> 5` gives numbers instead of characters.
          if section == .ranges, place == 2, !isInList { place = 0 }
          if section == .single, place == 1, !isInList { place = 0 }
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"):
          let start = index - 1
          while index < bytes.count, bytes[index] > 32, !"<>[]()/%".utf8.contains(bytes[index]) { index += 1 }
          let word = bytes[start..<min(index, start + 16)]
          if word.starts(with: "begin".utf8) {
            section = word.suffix(5).elementsEqual("range".utf8) ? .ranges : .single
            place = 0
          } else if word.starts(with: "end".utf8) {
            section = .none
          }
        default: break
        }
      }
    }
  }
}
