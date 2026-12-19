import Foundation

/// What the person has chosen to have filled in for them.
public struct Details: Codable, Equatable, Sendable {
  public var list: [Detail]

  public init(_ list: [Detail] = []) { self.list = list }

  /// The first one of a kind, which is the one to offer.
  public subscript(kind: Detail.Kind) -> String? { list.first { $0.kind == kind }?.value }

  var fits: Bool {
    list.count <= StoreLimits.details
      && list.allSatisfy {
        $0.value.count <= StoreLimits.detailCharacters && $0.label.count <= StoreLimits.detailCharacters
      }
  }
}

public struct Detail: Codable, Equatable, Identifiable, Sendable {
  /// An open set: a kind that a newer version added is kept, not lost, by an older one.
  public struct Kind: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let fullName = Kind(rawValue: "fullName")
    public static let firstName = Kind(rawValue: "firstName")
    public static let lastName = Kind(rawValue: "lastName")
    public static let dateOfBirth = Kind(rawValue: "dateOfBirth")
    public static let email = Kind(rawValue: "email")
    public static let phone = Kind(rawValue: "phone")
    public static let street = Kind(rawValue: "street")
    public static let city = Kind(rawValue: "city")
    public static let region = Kind(rawValue: "region")
    public static let postcode = Kind(rawValue: "postcode")
    public static let country = Kind(rawValue: "country")
    public static let company = Kind(rawValue: "company")
    public static let jobTitle = Kind(rawValue: "jobTitle")
    /// One the person named themselves. The name is in `label`.
    public static let own = Kind(rawValue: "own")
  }

  public var id: UUID
  public var kind: Kind
  /// The person's own name for it, for `own` or to tell two phone numbers apart.
  public var label: String
  public var value: String

  public init(id: UUID = UUID(), _ kind: Kind, _ value: String, label: String = "") {
    self.id = id
    self.kind = kind
    self.label = label
    self.value = value
  }
}

// Printing one of these, or a value that holds one, must not put it in a log.

extension Details: CustomStringConvertible, CustomReflectable {
  public var description: String { "Details" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension Detail: CustomStringConvertible, CustomReflectable {
  public var description: String { "Detail" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}
