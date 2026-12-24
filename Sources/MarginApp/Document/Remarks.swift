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
          text.highlight(of: letters, except: page.blackAreas).map { (page.id, $0) }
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
      let quote = mark.isPlace ? nil : quote(of: mark, on: page)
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

  /// The words a highlight lies on. They are looked up once, as soon as the page was read.
  func quote(of mark: Mark, on page: Page) -> String {
    guard let words = mark.highlight else { return mark.note?.text ?? Words.current.remarks.highlight }
    if let known = quotes[mark.id], known.areas == words.areas { return known.text }
    guard texts.text(on: page) != nil else { return Words.current.remarks.highlight }
    let all = texts.words(on: page)
    let text = words.areas.compactMap { WordRange.text(under: $0, in: all) }.joined(separator: " ")
    quotes[mark.id] = (words.areas, text.isEmpty ? Words.current.remarks.highlight : text)
    return text.isEmpty ? Words.current.remarks.highlight : text
  }
}
