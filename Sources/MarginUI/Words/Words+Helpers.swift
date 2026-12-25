import Foundation

extension Words {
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

  /// *“A.pdf”, “B.pdf” and “C.pdf”*. More names than a few would make a message nobody reads.
  static func names(_ files: [String]) -> String {
    let names = files.prefix(files.count > 4 ? 3 : 4).map { "“\($0)”" }
    let all = files.count > 4 ? names + ["\(files.count - 3) more"] : names
    return (all.count > 1 ? all.dropLast().joined(separator: ", ") + " and " : "") + (all.last ?? "")
  }
}
