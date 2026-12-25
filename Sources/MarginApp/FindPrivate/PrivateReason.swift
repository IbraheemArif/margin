import Foundation
import MarginUI

/// One reason to think that some words are private, or that they aren't. It says where it comes from, so that a test can
/// say why something was found.
struct Reason: Hashable, Sendable {
  enum Source: UInt8, CaseIterable, Sendable {
    // What stands around it.
    case saved, label, title, greeting, signature, overAddress, kin, role, dealing, contact, list, alike, age, birthWord
    // How it is written.
    case shape, longNumber, phoneShape, wayOfWriting, machineLine, postcode, street,
      houseName
    // What is known of its words.
    case firstName, unknownWord, capital, recogniser
    // What says that it isn't private.
    case notPrivateLabel, companyWord, placeWord, everydayWord, article
  }

  /// How strong it is: one strong reason is enough, or a few of the others together.
  enum Weight: Int, Sendable { case weak = 1, fair = 2, strong = 4, certain = 8 }

  /// Which sources count for nothing. Only a measurement leaves one out, to see what it brings.
  @TaskLocal static var leftOut: Set<Source> = []

  let source: Source
  /// Nil if it says that the words are nobody's.
  let kind: PrivateKind?
  let weight: Weight
  /// Counted from 0.
  let page: Int32

  init(_ source: Source, _ kind: PrivateKind?, _ weight: Weight, page: Int) {
    (self.source, self.kind, self.weight, self.page) = (source, kind, weight, Int32(page))
  }
}

/// Something that was seen in one place, with the reasons that this place gives.
struct Sighting: Sendable {
  enum Subject: Sendable {
    /// Its letters and digits, without what parts them.
    case number(String)
    case person(PersonName)
    /// What tells it from another one, and the parts of it that are looked for by themselves: *14 Alder Lane*.
    case address(Set<String>, parts: [String])
    /// What is written the same way everywhere: a mail address, somebody's birthday.
    case words(PrivateKind, String)
  }

  let subject: Subject
  /// As it is written there.
  let text: String
  let page: Int
  /// Among the tokens of its page.
  let tokens: Range<Int>
  var reasons: [Reason]
  /// What stands before a number that is too short to say anything by itself: *BSB* before *000-417*.
  var label: String?
  /// An office has it: it is free, or stands at the edge of the page with the name of a company.
  var isOfOffice = false
}

extension Collection<Reason> {
  /// The strongest reason of each source counts once, however often it was seen. What speaks against it is taken off.
  func weight(for kind: PrivateKind) -> Int {
    var strongest: [Reason.Source: Int] = [:]
    let leftOut = Reason.leftOut
    for reason in self where (reason.kind == kind || reason.kind == nil) && !leftOut.contains(reason.source) {
      strongest[reason.source] = Swift.max(strongest[reason.source] ?? 0, reason.weight.rawValue)
    }
    let against = Set(filter { $0.kind == nil }.map(\.source))
    return strongest.reduce(0) { $0 + (against.contains($1.key) ? -$1.value : $1.value) }
  }

  /// Less than this is no reason to show somebody anything.
  static var enough: Int { Reason.Weight.strong.rawValue }
}
