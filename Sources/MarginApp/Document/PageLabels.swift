import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Page numbers and a watermark: chosen in the margin while the pages show them, and then one thing that follows the
// pages. See `MarginCore.PageLabels`.

extension DocumentModel {
  /// Opens the panel in the margin: with the numbers or the watermark that are there, or else with what was chosen
  /// last time.
  func beginLabels(_ kind: LabelChoices.Kind) {
    guard sheet == nil else { return }
    leaveGrid()
    choose(nil)
    select(nil)
    marginRule.ask()
    let existing =
      switch kind {
      case .numbers: packet.labels.numbers.map(LabelChoices.init)
      case .watermark: packet.labels.watermark.map(LabelChoices.init)
      }
    labels = matched(existing ?? Settled.labels(kind) ?? LabelChoices(kind))
    // Escape is Cancel, wherever the keyboard was.
    desk?.takeKeyboard()
  }

  /// What is typed into a field of the panel. The pages show it once typing pauses, since every change goes through
  /// all of them.
  func typeLabels(_ choices: LabelChoices) {
    guard labels != nil else { return }
    labelsWait = true
    defer { labelsWait = false }
    labels = choices
  }

  /// Shows what is chosen on the pages. Called whenever it changes.
  func showLabels() {
    showingLabels?.cancel()
    showingLabels = nil
    if labelsWait {
      showingLabels = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(150))
        if !Task.isCancelled { self?.showLabels() }
      }
      return
    }
    if let labels, labels.matchesPage, matched(labels) != labels { return self.labels = matched(labels) }
    packet.trial = labels.map(tried)
    showChange(moves: false)
  }

  /// They are on the pages already, and are being changed.
  var labelsAreThere: Bool {
    switch labels?.kind {
    case .numbers: packet.labels.numbers != nil
    case .watermark: packet.labels.watermark != nil
    case nil: false
    }
  }

  /// How many pages have what is chosen.
  var labelledPages: Int {
    packet.pages.count { page in labels?.kind == .numbers ? page.number != nil : page.watermark != nil }
  }

  /// Puts them on the pages as they are chosen, in one step of undo.
  func putLabels() {
    guard let labels, labels.saysSomething else { return }
    let new = tried(labels)
    let isThere = labelsAreThere
    Settled.setLabels(labels)
    self.labels = nil
    let name =
      switch labels.kind {
      case .numbers: isThere ? "Change Page Numbers" : "Add Page Numbers"
      case .watermark: isThere ? "Change Watermark" : "Add Watermark"
      }
    change { $0.setLabels(new, named: name) }
    desk?.takeKeyboard()
  }

  /// Leaves the pages as they were. The button that was pressed goes with the panel, and the keyboard goes back to them.
  func cancelLabels() {
    labels = nil
    desk?.takeKeyboard()
  }

  /// Takes the numbers or the watermark off all pages.
  func removeLabels() {
    guard let kind = labels?.kind else { return }
    var new = packet.labels
    switch kind {
    case .numbers: new.numbers = nil
    case .watermark: new.watermark = nil
    }
    labels = nil
    change { $0.setLabels(new, named: kind == .numbers ? "Remove Page Numbers" : "Remove Watermark") }
    desk?.takeKeyboard()
  }

  /// Pages as they are with the numbers and the watermark that were added, and never with those that are only tried:
  /// for pages that leave the window while the panel is open.
  func pagesAsAdded(_ ids: [Page.ID]) -> [Page] {
    var added = packet
    added.trial = nil
    let pages = Dictionary(uniqueKeysWithValues: added.pages.map { ($0.id, $0) })
    return ids.compactMap { pages[$0] }
  }

  /// The labels of the pages with what is chosen in the place of the one kind.
  private func tried(_ choices: LabelChoices) -> PageLabels {
    var labels = packet.labels
    switch choices.kind {
    case .numbers: labels.numbers = choices.saysSomething ? PageNumbers(choices) : nil
    case .watermark: labels.watermark = choices.saysSomething ? Watermark(choices) : nil
    }
    return labels
  }

  /// With the font and size of the small print of the document, if that is chosen. A scan has none, and gets the Mac's.
  private func matched(_ choices: LabelChoices) -> LabelChoices {
    guard choices.matchesPage else { return choices }
    var matched = choices
    let style = packet.pages.prefix(8).lazy.compactMap { self.texts.words(on: $0).usualStyle }.first
    matched.font = style?.regular
    matched.size = style.map { (min(max($0.size, 8), 11) * 2).rounded() / 2 } ?? 10
    return matched
  }
}

extension LabelPlace {
  init(_ choices: LabelChoices) {
    self.init(
      edge: Edge(rawValue: choices.edge.rawValue) ?? .bottom, side: Side(rawValue: choices.side.rawValue) ?? .centre,
      distance: choices.distance)
  }
}

extension LabelPages {
  init(_ choices: LabelChoices) {
    self.init(
      Kind(rawValue: choices.pages.rawValue) ?? .all, from: choices.from, to: choices.to,
      countsLeftOut: choices.countsLeftOut)
  }
}

extension LabelLook {
  init(_ choices: LabelChoices) {
    let ink: Mark.Ink =
      switch choices.colour {
      case .black: .black
      case .blue: .blue
      case .rust: .pencil
      }
    self.init(
      font: choices.font, size: choices.size, ink: ink, isBold: choices.isBold,
      hasGround: choices.kind == .numbers && choices.hasGround, matchesPage: choices.matchesPage)
  }
}

extension PageNumbers {
  init(_ choices: LabelChoices) {
    self.init(
      words: choices.words, numerals: Numerals(rawValue: choices.numerals.rawValue) ?? .arabic, start: choices.start,
      place: LabelPlace(choices), pages: LabelPages(choices), look: LabelLook(choices))
  }
}

extension Watermark {
  init(_ choices: LabelChoices) {
    self.init(
      words: choices.words, isAcross: choices.isAcross, strength: choices.strength.share,
      place: LabelPlace(choices), pages: LabelPages(choices), look: LabelLook(choices))
  }
}

extension LabelChoices {
  init(_ numbers: PageNumbers) {
    self.init(.numbers)
    words = numbers.words
    numerals = Numerals(rawValue: numbers.numerals.rawValue) ?? .arabic
    start = numbers.start
    take(numbers.place, numbers.pages, numbers.look)
  }

  init(_ watermark: Watermark) {
    self.init(.watermark)
    words = watermark.words
    isAcross = watermark.isAcross
    strength = Strength(watermark.strength)
    take(watermark.place, watermark.pages, watermark.look)
  }

  private mutating func take(_ place: LabelPlace, _ pages: LabelPages, _ look: LabelLook) {
    edge = Edge(rawValue: place.edge.rawValue) ?? edge
    side = Side(rawValue: place.side.rawValue) ?? side
    distance = place.distance
    self.pages = Pages(rawValue: pages.kind.rawValue) ?? .all
    (from, to, countsLeftOut) = (pages.from, pages.to, pages.countsLeftOut)
    (font, size, isBold, hasGround, matchesPage) = (look.font, look.size, look.isBold, look.hasGround, look.matchesPage)
    colour =
      switch look.ink {
      case .blue: .blue
      case .pencil: .rust
      default: .black
      }
  }
}

extension Settled {
  /// What was chosen last time, for the next document.
  static func labels(_ kind: LabelChoices.Kind) -> LabelChoices? {
    store.data(forKey: key(kind)).flatMap { try? JSONDecoder().decode(LabelChoices.self, from: $0) }
  }

  package static func setLabels(_ choices: LabelChoices) {
    store.set(try? JSONEncoder().encode(choices), forKey: key(choices.kind))
  }

  private static func key(_ kind: LabelChoices.Kind) -> String {
    kind == .numbers ? "LastPageNumbers" : "LastWatermark"
  }
}
