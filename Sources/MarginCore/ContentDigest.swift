import CryptoKit
import Foundation

/// Which bytes a file holds, without holding them: their SHA-256.
public struct ContentDigest: Hashable, Sendable, Codable, CustomStringConvertible {
  /// 64 lowercase digits.
  public let hex: String

  public init(of data: Data) {
    hex = SHA256.hash(data: data).map { byte in
      let digits = String(byte, radix: 16)
      return digits.count == 1 ? "0" + digits : digits
    }.joined()
  }

  public init?(hex: String) {
    guard hex.utf8.count == 64, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102) ~= $0 })
    else { return nil }
    self.hex = hex
  }

  public init(from decoder: any Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let digest = ContentDigest(hex: text) else { throw Problem.savedWorkDamaged }
    self = digest
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(hex)
  }

  public var description: String { hex }
}
