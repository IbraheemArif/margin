import CoreGraphics
import Darwin

/// Safe ways to look things up in a PDF. Nothing in a file has to be what it claims to be.
enum PDFValue {
  static func number(_ key: String, in entries: CGPDFDictionaryRef) -> CGFloat? {
    var value: CGPDFReal = 0
    return CGPDFDictionaryGetNumber(entries, key, &value) && value.isFinite ? value : nil
  }

  static func whole(_ key: String, in entries: CGPDFDictionaryRef) -> Int? {
    number(key, in: entries).map { Int(max(-1e15, min(1e15, $0))) }
  }

  static func name(_ key: String, in entries: CGPDFDictionaryRef) -> String? {
    var value: UnsafePointer<CChar>?
    return CGPDFDictionaryGetName(entries, key, &value) ? value.map { String(cString: $0) } : nil
  }

  static func dictionary(_ key: String, in entries: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
    var value: CGPDFDictionaryRef?
    return CGPDFDictionaryGetDictionary(entries, key, &value) ? value : nil
  }

  static func stream(_ key: String, in entries: CGPDFDictionaryRef) -> CGPDFStreamRef? {
    var value: CGPDFStreamRef?
    return CGPDFDictionaryGetStream(entries, key, &value) ? value : nil
  }

  static func array(_ key: String, in entries: CGPDFDictionaryRef) -> CGPDFArrayRef? {
    var value: CGPDFArrayRef?
    return CGPDFDictionaryGetArray(entries, key, &value) ? value : nil
  }

  static func object(_ key: String, in entries: CGPDFDictionaryRef) -> CGPDFObjectRef? {
    var value: CGPDFObjectRef?
    return CGPDFDictionaryGetObject(entries, key, &value) ? value : nil
  }

  static func holds(_ key: String, in entries: CGPDFDictionaryRef) -> Bool {
    var value: CGPDFBoolean = 0
    if CGPDFDictionaryGetBoolean(entries, key, &value) { return value != 0 }
    return object(key, in: entries).map { CGPDFObjectGetType($0) != .null } ?? false
  }

  static func numbers(_ key: String, _ count: Int, in entries: CGPDFDictionaryRef) -> [CGFloat]? {
    guard let found = array(key, in: entries), CGPDFArrayGetCount(found) >= count else { return nil }
    var values: [CGFloat] = []
    for index in 0..<count {
      var value: CGPDFReal = 0
      guard CGPDFArrayGetNumber(found, index, &value), value.isFinite, abs(value) < 1e9 else { return nil }
      values.append(value)
    }
    return values
  }

  // MARK: - Objects

  static func objects(of array: CGPDFArrayRef, atMost limit: Int) -> [CGPDFObjectRef] {
    (0..<min(limit, CGPDFArrayGetCount(array))).compactMap { index in
      var value: CGPDFObjectRef?
      return CGPDFArrayGetObject(array, index, &value) ? value : nil
    }
  }

  static func name(_ object: CGPDFObjectRef) -> String? {
    var value: UnsafePointer<CChar>?
    return CGPDFObjectGetValue(object, .name, &value) ? value.map { String(cString: $0) } : nil
  }

  static func array(_ object: CGPDFObjectRef) -> CGPDFArrayRef? {
    var value: CGPDFArrayRef?
    return CGPDFObjectGetValue(object, .array, &value) ? value : nil
  }

  static func stream(_ object: CGPDFObjectRef) -> CGPDFStreamRef? {
    var value: CGPDFStreamRef?
    return CGPDFObjectGetValue(object, .stream, &value) ? value : nil
  }

  /// A dictionary, or the one that belongs to a stream.
  static func entries(_ object: CGPDFObjectRef) -> CGPDFDictionaryRef? {
    if let stream = stream(object) { return CGPDFStreamGetDictionary(stream) }
    var value: CGPDFDictionaryRef?
    return CGPDFObjectGetValue(object, .dictionary, &value) ? value : nil
  }

  // MARK: - Looking up what an instruction names

  static func resource(_ category: String, from scanner: CGPDFScannerRef) -> CGPDFObjectRef? {
    var name: UnsafePointer<CChar>?
    guard CGPDFScannerPopName(scanner, &name), let name else { return nil }
    return CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), category, name)
  }

  static func dictionary(resource category: String, from scanner: CGPDFScannerRef) -> CGPDFDictionaryRef? {
    resource(category, from: scanner).flatMap { entries($0) }
  }

  static func stream(resource category: String, from scanner: CGPDFScannerRef) -> CGPDFStreamRef? {
    resource(category, from: scanner).flatMap { stream($0) }
  }

  /// The strings a text instruction shows: one, or several with gaps between them.
  static func strings(from scanner: CGPDFScannerRef) -> [CGPDFStringRef] {
    var one: CGPDFStringRef?
    if CGPDFScannerPopString(scanner, &one), let one { return [one] }
    var several: CGPDFArrayRef?
    guard CGPDFScannerPopArray(scanner, &several), let several else { return [] }
    return (0..<CGPDFArrayGetCount(several)).compactMap { index in
      var value: CGPDFStringRef?
      return CGPDFArrayGetString(several, index, &value) ? value : nil
    }
  }
}

/// Ends the reading of a stream at once. The system has a function for that, but its header doesn't say since
/// when, so it is looked up instead of taken for granted. Without it the rest is read without effect.
enum ScannerStop {
  private static let function: (@convention(c) (CGPDFScannerRef) -> Void)? = {
    let anyImage = UnsafeMutableRawPointer(bitPattern: -2)
    return dlsym(anyImage, "CGPDFScannerStop").map {
      unsafeBitCast($0, to: (@convention(c) (CGPDFScannerRef) -> Void).self)
    }
  }()

  static func stop(_ scanner: CGPDFScannerRef) { function?(scanner) }
}
