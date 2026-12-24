import Foundation

/// The little HTTP through which the person is heard: one request after another, only from this Mac.
final class Door: Sendable {
  struct Closed: LocalizedError {
    let port: UInt16
    var errorDescription: String? { "Port \(port) is taken: \(String(cString: strerror(errno)))" }
  }

  typealias Take = @Sendable (_ words: [String], _ reply: @escaping @Sendable (String) -> Void) -> Void
  private let ear: Int32

  init(port: UInt16, _ take: @escaping Take) throws {
    ear = socket(AF_INET, SOCK_STREAM, 0)
    var yes: Int32 = 1
    setsockopt(ear, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
    let isBound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(ear, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard isBound == 0, listen(ear, 8) == 0 else { throw Closed(port: port) }
    // Whoever hangs up in the middle doesn't take the room with them.
    signal(SIGPIPE, SIG_IGN)
    Thread.detachNewThread { [ear] in
      while true {
        let line = accept(ear, nil, nil)
        guard line >= 0 else { return }
        Self.hear(line, take)
      }
    }
  }

  func close() { Darwin.close(ear) }

  private static func hear(_ line: Int32, _ take: Take) {
    var patience = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(line, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
    guard let body = body(from: line), let words = try? JSONDecoder().decode([String].self, from: body) else {
      return answer(line, "Say it as a list of words.")
    }
    let isDone = DispatchSemaphore(value: 0)
    take(words) {
      answer(line, $0)
      isDone.signal()
    }
    isDone.wait()
  }

  private static func body(from line: Int32) -> Data? {
    var all = Data()
    let gap = Data("\r\n\r\n".utf8)
    var piece = [UInt8](repeating: 0, count: 16_384)
    while all.count < 1_000_000 {
      if let end = all.range(of: gap) {
        let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).lowercased()
        let length = head.split(separator: "\r\n").first { $0.hasPrefix("content-length:") }
          .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) }
        guard let length else { return nil }
        if all.count - end.upperBound >= length { return all[end.upperBound...].prefix(length) }
      }
      let count = recv(line, &piece, piece.count, 0)
      guard count > 0 else { return nil }
      all.append(contentsOf: piece[..<count])
    }
    return nil
  }

  private static func answer(_ line: Int32, _ words: String) {
    let body = Data(words.utf8)
    let head =
      "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    var left = (Data(head.utf8) + body)[...]
    while !left.isEmpty {
      let sent = left.withUnsafeBytes { send(line, $0.baseAddress, $0.count, 0) }
      guard sent > 0 else { break }
      left = left.dropFirst(sent)
    }
    Darwin.close(line)
  }
}
