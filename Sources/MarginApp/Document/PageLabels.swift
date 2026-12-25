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
    if let labels, labels.matchesPage, matched(labels) != labels {
      labelsAreMatched = true
      defer { labelsAreMatched = false }
      return self.labels = matched(labels)
    }
    let trial = labels.map(tried)
    adjust { $0.trial = trial }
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
    takeLabels(asSeen: true)
    desk?.takeKeyboard()
  }

  /// For whoever goes on without pressing *Add*. What was chosen or typed is kept, as a text is that is being typed. What
  /// was only looked at goes, and the pages stop showing it. *Cancel* and Escape throw away both.
  ///
  /// - Parameter asSeen: Pages are about to leave. They go as they are seen, whatever was done in the panel.
  func takeLabels(asSeen: Bool = false) {
    guard let labels else { return }
    guard asSeen || labelsAreChosen else { return self.labels = nil }
    let new = tried(matched(labels))
    let isThere = labelsAreThere
    if labels.saysSomething { Settled.setLabels(labels) }
    self.labels = nil
    guard new != packet.labels else { return }
    // Without words there is nothing on the pages any more, and that is what they show.
    let name =
      switch (labels.kind, labels.saysSomething) {
      case (.numbers, false): "Remove Page Numbers"
      case (.numbers, true): isThere ? "Change Page Numbers" : "Add Page Numbers"
      case (.watermark, false): "Remove Watermark"
      case (.watermark, true): isThere ? "Change Watermark" : "Add Watermark"
      }
    change { $0.setLabels(new, named: name) }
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

  /// The document with the numbers and the watermark that were added, and never with those that are only tried: for what
  /// was asked for before the panel was opened, and is still being made.
  var packetAsAdded: Packet {
    var added = packet
    added.trial = nil
    return added
  }

  /// Pages that are carried out of the window, as they are seen.
  func pagesAsSeen(_ ids: [Page.ID]) -> [Page] {
    finishLargeStep()
    takeLabels(asSeen: true)
    return ids.compactMap { packet.page($0) }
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
  /// How the numbers or the watermark looked last time and where they stood, for the next document. What they said isn't
  /// among it: the settings aren't encrypted, and the next document may be somebody else's.
  static func labels(_ kind: LabelChoices.Kind) -> LabelChoices? {
    store.data(forKey: key(kind)).flatMap { try? JSONDecoder().decode(LookOfLabels.self, from: $0) }.map { look in
      var choices = LabelChoices(kind)
      look.dress(&choices)
      return choices
    }
  }

  static func setLabels(_ choices: LabelChoices) {
    store.set(try? JSONEncoder().encode(LookOfLabels(choices)), forKey: key(choices.kind))
  }

  /// Version 0.9.1 kept the words too, in the open. They go the first time that a newer one starts, and the look stays.
  static func forgetWordsOfLabels() {
    for kind in [LabelChoices.Kind.numbers, .watermark] where store.object(forKey: key(kind)) != nil {
      if let look = labels(kind) { setLabels(look) } else { store.removeObject(forKey: key(kind)) }
    }
  }

  private static func key(_ kind: LabelChoices.Kind) -> String {
    kind == .numbers ? "LastPageNumbers" : "LastWatermark"
  }
}

/// All of a choice of page numbers or a watermark that may stand in the settings. It has no place for words, so nobody
/// can keep them by mistake. The names are those of `LabelChoices`, which 0.9.1 kept as a whole.
private struct LookOfLabels: Codable {
  private var edge: LabelChoices.Edge
  private var side: LabelChoices.Side
  private var distance: CGFloat
  private var numerals: LabelChoices.Numerals
  private var font: String?
  private var matchesPage: Bool
  private var size: CGFloat?
  private var colour: LabelChoices.Colour
  private var isBold: Bool
  private var hasGround: Bool
  private var isAcross: Bool
  private var strength: LabelChoices.Strength

  init(_ choices: LabelChoices) {
    (edge, side, distance, numerals) = (choices.edge, choices.side, choices.distance, choices.numerals)
    (font, matchesPage, size, colour) = (choices.font, choices.matchesPage, choices.size, choices.colour)
    (isBold, hasGround, isAcross, strength) = (choices.isBold, choices.hasGround, choices.isAcross, choices.strength)
  }

  func dress(_ choices: inout LabelChoices) {
    (choices.edge, choices.side, choices.distance, choices.numerals) = (edge, side, distance, numerals)
    (choices.font, choices.matchesPage, choices.size, choices.colour) = (font, matchesPage, size, colour)
    (choices.isBold, choices.hasGround) = (isBold, hasGround)
    (choices.isAcross, choices.strength) = (isAcross, strength)
  }
}
