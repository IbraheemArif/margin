import Foundation

/// Ceilings on what can be stored, and on what a file in the store's folder can make the app read.
public enum StoreLimits {
  /// The same ceiling the app has for a PDF it opens.
  public static let attachmentBytes = 500_000_000
  /// Twice as many as one state of the app can name, so that all of them can be exchanged for others before the
  /// first ones are deleted.
  public static let attachmentsPerDocument = 2_000
  public static let stateBytes = 200_000_000

  public static let details = 500
  public static let detailCharacters = 10_000

  public static let signatures = 50
  public static let pointsPerSignature = 100_000

  static let personBytes = 100_000_000
  static let ledgerBytes = 50_000_000
  /// The small part of a record that can be read without the rest.
  static let frontBytes = 1_000_000
}
