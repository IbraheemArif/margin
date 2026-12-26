import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// What the person highlights and writes in the margin. It is for them alone and never in a copy.

/// A remark while it is being written. It is on no page before it says something.
struct RemarkInHand: Equatable {
  var mark: Mark
  let page: Page.ID
  let isNew: Bool
  var draft: String
}

extension DocumentModel {
  // MARK: Writing one

  /// Writes beside the words that are selected, which are highlighted with it.
  public func remarkOnSelectedWords() {
    withSelectedWords { [weak self] parts in
      self?.remark(
        on: parts.compactMap { page, text, letters in
          text.highlight(of: text.wholeWords(around: letters), except: page.blackAreas).map { (page.id, $0) }
        })
    }
  }

  /// Highlights some words, and writes beside the first of them.
  func remark(on parts: [(page: Page.ID, words: Highlight)]) {
    let before = Set(parts.first.flatMap { page($0.page) }?.marks.map(\.id) ?? [])
    endRemark()
    highlight(parts, .yellow)
    // The words may have been highlighted before, and then it is about that highlight.
    guard let (id, words) = parts.first, let page = page(id) else { return }
    let mark =
      page.marks.last { $0.highlight != nil && !before.contains($0.id) }
      ?? page.marks.last { mark in
        words.areas.first.map { area in mark.highlight?.areas.contains { $0.intersects(area) } == true } ?? false
      }
    if let mark { write(beside: mark.id) }
  }

  /// Begins one beside a place where nothing is marked.
  func beginRemark(beside height: CGFloat, on id: Page.ID) {
    leaveGrid()
    marginRule.ask()
    endTyping()
    guard let page = page(id) else { return }
    let y = min(max(height, 8), page.size.height - 8)
    let area = CGRect(x: max(page.size.width - 40, 0), y: y - 7, width: min(30, page.size.width), height: 14)
    remark = RemarkInHand(mark: .remark("", beside: area), page: id, isNew: true, draft: "")
    desk?.handChanged()
  }

  func write(beside id: Mark.ID) {
    endTyping()
    select(nil)
    guard let page = packet.page(with: id), let mark = page[id] else { return }
    marginRule.ask()
    remark = RemarkInHand(mark: mark, page: page.id, isNew: false, draft: mark.remark ?? "")
    desk?.handChanged()
  }

  func typeRemark(_ text: String) {
    guard remark != nil, remark?.draft != text else { return }
    remark?.draft = String(text.prefix(4_000))
    desk?.handChanged()
  }

  /// Keeps what it says. One that says nothing is gone.
  func endRemark() {
    guard let done = remark else { return }
    remark = nil
    let text = done.draft.trimmingCharacters(in: .whitespacesAndNewlines)
    if done.isNew {
      if !text.isEmpty {
        var mark = done.mark
        mark.remark = text
        change { try $0.add(mark, to: done.page) }
        sayThatNotesStay()
      }
    } else if text != done.mark.remark ?? "" {
      change { try $0.setRemark(of: done.mark.id, to: text) }
      sayThatNotesStay()
    }
    desk?.handChanged()
  }

  /// Once in each document. With Note in hand the toolbar says it.
  private func sayThatNotesStay() {
    guard !saidNotesStay, message == nil, tool != .note else { return }
    saidNotesStay = true
    say(Words.current.remarks.staysHere, id: "remarks")
  }

  func deleteRemark(_ id: Mark.ID) {
    remark = nil
    change { $0.delete(marks: [id]) }
  }

  // MARK: In the margin

  /// The highlights and remarks on a page.
  ///
  /// - Parameter written: The one that is being written, with what it says so far.
  func ownFacts(on page: Page, writing written: RemarkInHand? = nil) -> [NoteFact] {
    page.marks.compactMap { mark -> NoteFact? in
      guard mark.highlight != nil || mark.remark != nil else { return nil }
      let quote =
        mark.isPlace
        ? nil : MarginQuote(quote(of: mark, on: page), ink: mark.highlight == nil ? nil : Swatch(mark.ink))
      if let written, written.mark.id == mark.id {
        return NoteFact(
          target: .mark(mark.id), title: written.draft, beside: .area(mark.frame, page: page.id), isCounted: false,
          own: .writing(quote: quote))
      }
      return NoteFact(
        target: .mark(mark.id), title: "", beside: .area(mark.frame, page: page.id), isCounted: false,
        own: .marked(quote: quote, remark: mark.remark))
    }
  }

  /// All of them, with the one that is being written, and what can be done with the words that are selected.
  func ownNotes(_ known: [PageNotes]) -> [PageNotes] {
    var notes = known
    if let remark {
      if remark.isNew {
        let fact = NoteFact(
          target: .mark(remark.mark.id), title: remark.draft, beside: .area(remark.mark.frame, page: remark.page),
          isCounted: false, own: .writing(quote: nil))
        notes += [same(PageNotes([fact], on: remark.page), .newRemark)].compactMap(\.self)
      } else if let page = page(remark.page) {
        let written = same(PageNotes(ownFacts(on: page, writing: remark), on: page.id), .writing)
        if let written, let index = notes.firstIndex(where: { $0.page == page.id }) { notes[index] = written }
      }
    } else if tool == nil || tool == .fill, typing == nil, let (page, letters) = selectedLetters.first,
      let area = texts.text(on: page)?.areas(of: letters, except: page.blackAreas).first
    {
      let fact = NoteFact(
        target: .chosenWords, title: "", beside: .area(area, page: page.id), isCounted: false,
        own: .chosen(canEdit: canRewrite))
      notes += [same(PageNotes([fact], on: page.id), .chosenWords)].compactMap(\.self)
    }
    return notes
  }

  /// The words a highlight lies on, or those of a text. They are looked up once, as soon as the page was read, and again
  /// when something is covered or uncovered.
  ///
  /// It is shown in the margin and copied with the notes, so what is black on the page is black here too, also if only a
  /// part of a word is.
  func quote(of mark: Mark, on page: Page) -> String {
    let nothing = Words.current.remarks.highlight
    let covers = page.marks.compactMap(\.cover)
    guard let words = mark.highlight else {
      guard let note = mark.note else { return nothing }
      let typed = page.typed.first { $0.mark == mark.id }?.words ?? []
      let words = typed.map { word in
        (word.text, word.areas.first { area in covers.contains { area.isTouched(by: $0.area) } })
      }
      guard words.contains(where: { $0.1 != nil }) else { return note.text }
      return Self.quote(zip(words, typed).map { ($0.0, $0.1 ?? $1.area) }, except: covers)
    }
    if let known = quotes[mark.id], known.areas == words.areas, known.covers == covers { return known.text }
    guard texts.text(on: page) != nil else { return nothing }
    let all = texts.words(on: page)
    let text = words.areas.map { area in
      Self.quote(all.filter { area.isMostly(over: $0.area) }.map { ($0.text, $0.area) }, except: covers)
    }.filter { !$0.isEmpty }.joined(separator: " ")
    quotes[mark.id] = (words.areas, covers, text.isEmpty ? nothing : text)
    return text.isEmpty ? nothing : text
  }

  /// Words in their order. Those that are covered side by side are one thing that isn't said.
  private static func quote(_ words: [(text: String, area: CGRect)], except covers: [Blackout]) -> String {
    var said: [String] = []
    let names = Words.current.remarks
    for word in words {
      let over = covers.filter { word.area.isTouched(by: $0.area) }
      let covered = over.contains { $0.paper == nil } ? names.blackedOut : names.whitedOut
      if over.isEmpty { said.append(word.text) } else if said.last != covered { said.append(covered) }
    }
    return said.joined(separator: " ")
  }
}

extension CGRect {
  /// Whether black lies on this word or a part of it, as `PrintedText` sees it: it is drawn with a little room, which
  /// doesn't cover the words beside it.
  fileprivate func isTouched(by black: CGRect) -> Bool {
    let room = min(min(width, height) * 0.2, 2)
    return black.intersects(insetBy(dx: room, dy: room))
  }

  /// Whether a highlight lies on most of a word.
  fileprivate func isMostly(over word: CGRect) -> Bool {
    let part = intersection(word)
    return !part.isNull && part.width * part.height > word.width * word.height * 0.4
  }
}
