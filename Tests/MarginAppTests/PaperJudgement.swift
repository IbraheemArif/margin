import CoreGraphics
import Foundation
import MarginUI

@testable import MarginApp

/// What *Find private* did with a paper, against the answers.
///
/// It looks at the page and not at the words that the app says it found. Whatever isn't under the black can be read.
struct PaperJudgement: Sendable {
  struct Miss: Sendable {
    var place: TestPaper.Place
    /// What can still be read of it.
    var readable: String
    var isPartly: Bool
    /// Kinds that found it, and that are off in the beginning.
    var offKinds: Set<PrivateKind>
  }
  struct WrongKind: Sendable {
    var place: TestPaper.Place
    var kinds: Set<PrivateKind>
  }
  struct ForNothing: Sendable {
    var kind: PrivateKind
    var text: String
    /// Counted from 1.
    var page: Int
    var why: [String]
  }

  let paper: String
  let details: Int
  /// Without the first names that stand alone, which are counted by themselves.
  let places: [TestPaper.Place]
  let firstNames: Int
  private(set) var missed: [Miss] = []
  private(set) var missedFirstNames: [Miss] = []
  private(set) var wrongKind: [WrongKind] = []
  private(set) var forNothing: [ForNothing] = []
  /// The list has one for each detail that is taken in the beginning, and one above them for each kind.
  let lines: Int
  let time: Duration

  /// The kind that an answer asks for. The app has called accounts numbers since before there were these answers, and work
  /// that somebody kept says it like that.
  static func kind(of answer: String) -> PrivateKind? { answer == "account" ? .number : PrivateKind(rawValue: answer) }

  /// - Parameters:
  ///   - pages: Those of the open document, in their order.
  ///   - listed: How many details the list has that begin on.
  init(of paper: TestPaper, found: [PrivatePlace], on pages: [UUID], listed: Int? = nil, time: Duration = .zero) {
    (self.paper, self.time) = (paper.name, time)
    details = paper.detailCount
    places = paper.places.filter { !$0.isFirstNameAlone }
    firstNames = paper.places.count - places.count
    lines = listed ?? found.count { $0.beginsOn && $0.kind.isUsuallyPrivate }
    let all = found.map { item in
      Black(
        item: item, page: pages.firstIndex(of: item.place.page) ?? 0,
        areas: item.place.areas.map { Cover.over($0, text: nil).area },
        isOn: item.beginsOn && item.kind.isUsuallyPrivate)
    }
    judgePlaces(of: paper, all)
    judgeFound(on: paper, all.filter(\.isOn))
  }

  /// What would be black after pressing the button.
  private struct Black {
    var item: PrivatePlace
    var page: Int
    var areas: [CGRect]
    var isOn: Bool
  }

  private static func isBlack(_ letter: TestPaper.Letter, under areas: [CGRect]) -> Bool {
    // One without a place can't be seen either.
    letter.points.allSatisfy { point in areas.contains { $0.contains(point) } }
  }

  private mutating func judgePlaces(of paper: TestPaper, _ all: [Black]) {
    var letters: [Int: [TestPaper.Letter]] = [:]
    for letter in paper.letters.joined() where letter.counts {
      if case .mustFind(let place) = letter.says { letters[place, default: []].append(letter) }
    }
    for (index, place) in paper.places.enumerated() {
      let mine = letters[index] ?? []
      let here = all.filter { $0.page == place.page - 1 }
      let on = here.filter(\.isOn).flatMap(\.areas)
      let open = mine.filter { !Self.isBlack($0, under: on) }
      /// How many of its letters some of the black covers.
      func covered(by some: [Black]) -> Int {
        let areas = some.flatMap(\.areas)
        return mine.count { Self.isBlack($0, under: areas) }
      }
      if !open.isEmpty || mine.isEmpty {
        let off = here.filter { !$0.isOn && covered(by: [$0]) > 0 }
        let miss = Miss(
          place: place, readable: mine.isEmpty ? place.text : Self.words(open), isPartly: open.count < mine.count,
          offKinds: Set(off.map(\.item.kind)))
        if place.isFirstNameAlone { missedFirstNames.append(miss) } else { missed.append(miss) }
      } else if !place.isFirstNameAlone {
        let right = Self.kind(of: place.kind)
        let isRight = covered(by: here.filter { $0.isOn && $0.item.kind == right }) * 2 >= mine.count
        guard !isRight else { continue }
        let over = here.filter { $0.isOn && covered(by: [$0]) > 0 }
        wrongKind.append(WrongKind(place: place, kinds: Set(over.map(\.item.kind))))
      }
    }
  }

  private mutating func judgeFound(on paper: TestPaper, _ found: [Black]) {
    for one in found where paper.letters.indices.contains(one.page) {
      let words = Dictionary(grouping: paper.letters[one.page].filter(\.counts), by: \.word)
      var why: [String] = []
      var beside: [String] = []
      for (_, word) in words.sorted(by: { $0.key < $1.key }) {
        let black = word.filter { Self.isBlack($0, under: one.areas) }
        guard !black.isEmpty else { continue }
        for letter in black {
          let reason: String? =
            switch letter.says {
            case .trap(let text, let reason): "“\(text)” is \(reason)"
            case .off(let text): "begins off: \(text)"
            case .nothing, .mustFind, .unclear: nil
            }
          let asKind = letter.wrongAs.filter { Self.kind(of: $0.key) == one.item.kind }.values
          for reason in [reason].compactMap(\.self) + asKind where !why.contains(reason) { why.append(reason) }
        }
        // An *s* after a name belongs to it, and half a word by the edge isn't one that was found.
        if word.allSatisfy({ $0.says == .nothing }), black.count * 2 >= word.count { beside.append(Self.words(word)) }
      }
      if !beside.isEmpty { why.append("in none of the lists: “\(beside.joined(separator: " "))”") }
      guard !why.isEmpty else { continue }
      forNothing.append(ForNothing(kind: one.item.kind, text: one.item.place.text, page: one.page + 1, why: why))
    }
  }

  private static func words(_ letters: [TestPaper.Letter]) -> String {
    var (text, word) = ("", letters.first?.word)
    for letter in letters {
      if letter.word != word { text += " " }
      text.append(letter.character)
      word = letter.word
    }
    return text
  }
}
