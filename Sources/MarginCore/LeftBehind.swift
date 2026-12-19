import CoreGraphics
import Foundation

/// What a PDF can hold besides the pages one sees. A copy is drawn from scratch and has none of it,
/// so whoever sends one is told.
public enum LeftBehind: CaseIterable, Sendable {
  case links
  /// The chapters, which other apps show beside the pages.
  case contents
  /// What someone wrote in a comment. What can be seen of it on the page is in the copy.
  case comments
  /// Places to fill in. What is written in them is in the copy as well.
  case fields
  /// Other files that are in this one.
  case attachments
  /// One that other apps can check, and not a name that was drawn on a line.
  case signature
  case password
}

extension Page {
  /// What its file has that a copy with this page can't carry: on the page, or for all of them.
  public var leavesBehind: Set<LeftBehind> {
    // A page that a picture took the place of had it as well.
    guard case .file(let file, let index) = (original ?? sheet).content else { return [] }
    return file.leftBehind.union(file.leftOnPages[index])
  }
}

// Files are read here as if they had been made to do harm, so nothing is followed without an end.

extension LeftBehind {
  /// No page has that many. Two pages can name the same list, and five hundred can as well.
  private static let mostOnPage = 2_000
  private static let mostParents = 16

  /// What lies on a page.
  static func on(_ page: CGPDFPage) -> Set<LeftBehind> {
    guard let notes = page.dictionary?.array("Annots") else { return [] }
    return notes.dictionaries(atMost: mostOnPage).reduce(into: []) { found, note in
      if let kind = kind(of: note) { found.insert(kind) }
    }
  }

  private static func kind(of note: CGPDFDictionaryRef) -> LeftBehind? {
    switch note.name("Subtype") {
    case "Link": return .links
    case "Widget": return isSigned(note) ? .signature : .fields
    // The first is the window of another one, and the words of the second are on the page itself.
    case "Popup", "FreeText", nil: return nil
    case "FileAttachment": return .attachments
    default: return note.text("Contents").isEmpty ? nil : .comments
    }
  }

  /// What belongs to the whole file.
  static func of(_ file: CGPDFDocument) -> Set<LeftBehind> {
    var found: Set<LeftBehind> = []
    guard let root = file.catalog else { return found }
    if root.dictionary("Outlines")?.dictionary("First") != nil { found.insert(.contents) }
    if let files = root.dictionary("Names")?.dictionary("EmbeddedFiles"),
      [files.array("Names"), files.array("Kids")].contains(where: { $0.map(CGPDFArrayGetCount) ?? 0 > 0 })
    {
      found.insert(.attachments)
    }
    // A signature needn't be seen on any page.
    let fields = root.dictionary("AcroForm")?.array("Fields")?.dictionaries(atMost: mostOnPage)
    if fields?.contains(where: isSigned) == true { found.insert(.signature) }
    return found
  }

  /// Whether a field is one for a digital signature and has one. A field can have both from the one it
  /// is a part of.
  private static func isSigned(_ field: CGPDFDictionaryRef) -> Bool {
    var (isForOne, hasOne) = (false, false)
    var next: CGPDFDictionaryRef? = field
    for _ in 0..<mostParents {
      guard let here = next else { break }
      if !isForOne { isForOne = here.name("FT") == "Sig" }
      if !hasOne { hasOne = here.dictionary("V") != nil }
      next = here.dictionary("Parent")
    }
    return isForOne && hasOne
  }
}

extension CGPDFDictionaryRef {
  fileprivate func dictionary(_ key: String) -> CGPDFDictionaryRef? {
    var found: CGPDFDictionaryRef?
    return CGPDFDictionaryGetDictionary(self, key, &found) ? found : nil
  }

  fileprivate func array(_ key: String) -> CGPDFArrayRef? {
    var found: CGPDFArrayRef?
    return CGPDFDictionaryGetArray(self, key, &found) ? found : nil
  }

  fileprivate func name(_ key: String) -> String? {
    var found: UnsafePointer<CChar>?
    guard CGPDFDictionaryGetName(self, key, &found), let found else { return nil }
    return String(cString: found)
  }

  fileprivate func text(_ key: String) -> String {
    var found: CGPDFStringRef?
    guard CGPDFDictionaryGetString(self, key, &found), let found else { return "" }
    let text = CGPDFStringCopyTextString(found) as String? ?? ""
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension CGPDFArrayRef {
  fileprivate func dictionaries(atMost limit: Int) -> [CGPDFDictionaryRef] {
    (0..<min(CGPDFArrayGetCount(self), limit)).compactMap { index in
      var found: CGPDFDictionaryRef?
      return CGPDFArrayGetDictionary(self, index, &found) ? found : nil
    }
  }
}
