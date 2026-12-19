import Foundation
import MarginApp

/// The made-up documents as files, in a folder of their own.
public struct SampleFiles {
  public let folder: URL
  public let form: URL
  public let agreement: URL
  public let statement: URL
  public let invoice: URL

  public init() throws {
    folder = URL.temporaryDirectory.appending(path: "desk-check-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    form = folder.appending(path: "New patient.pdf")
    agreement = folder.appending(path: "Rental agreement.pdf")
    statement = folder.appending(path: "Statement.pdf")
    invoice = folder.appending(path: "Invoice.pdf")
    try Papers.form().write(to: form)
    try Papers.agreement().write(to: agreement)
    try Papers.statement().write(to: statement)
    try Papers.invoice().write(to: invoice)
  }

  public func add(_ data: Data, named name: String) throws -> URL {
    let file = folder.appending(path: name)
    try data.write(to: file)
    return file
  }

  public func delete() { try? FileManager.default.removeItem(at: folder) }
}

extension Engines {
  /// Those of the app, except that the blanks of the samples are known.
  @MainActor
  public static func standIns(_ keeper: Keeper? = nil) -> Engines {
    var engines = Engines.real(keeper)
    engines.forms = SampleForms()
    return engines
  }

  /// The stand-ins, for a made-up person who has told the app her details. Nothing is written
  /// anywhere.
  @MainActor
  public static func samples(hasSignature: Bool = false) -> Engines {
    .standIns(
      Keeper(
        WorkInMemory(details: nora, signatures: hasSignature ? [Writing.signature] : [])))
  }

  public static var nora: [DetailKind: String] {
    [
      .name: "Nora Ellis", .phone: "555-0104", .address: "14 Alder Lane, Apartment 3",
      .city: "Port Ellery", .postcode: "PE4 7LN",
    ]
  }
}
