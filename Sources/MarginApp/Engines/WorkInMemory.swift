import Foundation
import MarginCore

/// Keeps everything until the app quits, and writes nothing anywhere.
///
/// It stands in for the encrypted store. Writing private things to disk without encryption in the
/// meantime would break a promise the app makes, so it doesn't.
public actor WorkInMemory: WorkKeeping {
  public nonisolated let lastsAfterQuitting = false
  private var works: [ContentDigest: KeptWork] = [:]
  private var known: [DetailKind: String] = [:]
  private var names: [StoredSignature] = []

  public init(details: [DetailKind: String] = [:], signatures: [StoredSignature] = []) {
    known = details
    names = signatures
  }

  public func work(on document: ContentDigest) -> KeptWork? { works[document] }
  public func keep(_ work: KeptWork) { works[work.digest] = work }
  public func documents() -> [KeptWork] { works.values.sorted { $0.changedAt > $1.changedAt } }
  public func forget(_ document: ContentDigest) { works[document] = nil }

  public func forgetEverything() {
    works = [:]
    known = [:]
    names = []
  }

  public func details() -> [DetailKind: String] { known }
  public func keep(_ details: [DetailKind: String]) { known = details }
  public func signatures() -> [StoredSignature] { names }
  public func keep(_ signatures: [StoredSignature]) { names = signatures }
}
