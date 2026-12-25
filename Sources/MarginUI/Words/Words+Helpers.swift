import Foundation

extension Words {
  /// One to ten in words, as in a letter, and from 11 on in digits. Where nothing is compared with it: on buttons, in rows
  /// of values, in counts such as *2 of 5* and in messages that count pages or places it is always digits.
  static func spelled(_ number: Int, capital: Bool = false) -> String {
    let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    guard words.indices.contains(number - 1) else { return String(number) }
    return capital ? words[number - 1].capitalized : words[number - 1]
  }

  static func all(_ names: [String]) -> String {
    (names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " : "") + (names.last ?? "")
  }

  /// *page 2*, *pages 2 and 3*, and pages that follow one another as *pages 2 to 9*.
  static func list(_ pages: [Int], of name: String = "page") -> String {
    guard let first = pages.first, let last = pages.last else { return "" }
    if pages.count == 1 { return "\(name) \(first)" }
    if pages.count > 2, last - first == pages.count - 1 { return "\(name)s \(first) to \(last)" }
    if pages.count > 6 { return "\(pages.count) \(name)s" }
    return "\(name)s " + pages.dropLast().map(String.init).joined(separator: ", ") + " and \(last)"
  }

  /// *“A”, “B” and “C”*. More names than a few would make a message nobody reads.
  static func names(_ files: [String]) -> String {
    let names = files.prefix(files.count > 4 ? 3 : 4).map { "“\($0)”" }
    let all = files.count > 4 ? names + ["\(files.count - 3) more"] : names
    return (all.count > 1 ? all.dropLast().joined(separator: ", ") + " and " : "") + (all.last ?? "")
  }
}
