import Foundation
import MarginCore
import MarginUI

// Somebody presses Tab and types before the blanks are found. It isn't lost.

/// What was typed for the first blank while nobody knew yet where that is.
struct EarlyTyping {
  let id = UUID()
  var letters = ""
  /// Tab or Return was pressed after it, so nobody knows any more which blank the letters were for. None of them is
  /// written then, but they don't take up tools either.
  var isLost = false

  /// Nobody waits longer than this for a blank. Whatever comes then would come out of nowhere.
  static let longest: Duration = .seconds(10)
  /// Somebody who is still typing when that is over doesn't take up a tool with each letter.
  static let pause: TimeInterval = 1
}

extension DocumentModel {
  /// Tab was pressed and no blank is known, but pages are still looked through. Returns false if there is nothing to
  /// wait for.
  func waitForBlank() -> Bool {
    guard early == nil, isReadyForBlank, !hasBlanks, !lookedThrough.isEmpty else { return early != nil }
    let new = EarlyTyping()
    early = new
    if tool == .fill { desk?.announce(Words.current.margin.looksForBlanks) }
    Task { [weak self] in
      try? await Task.sleep(for: EarlyTyping.longest)
      if self?.early?.id == new.id { self?.early = nil }
    }
    return true
  }

  /// Nothing else is going on that the letters could be meant for.
  private var isReadyForBlank: Bool {
    (tool == .fill || tool == nil) && typing == nil && activeBlank == nil && sheet == nil && carried == nil
      && hiding == nil && cropping == nil && labels == nil && remark == nil && !gridIsOpen && !hasSelection
  }

  /// A letter for the blank that isn't known yet. Whoever types wants to write, so Fill in is taken, and a scan is looked
  /// through.
  func typeEarly(_ letters: String) {
    early?.letters += letters
    typedEarly = .now
    guard tool == nil, early?.isLost == false, let kept = early else { return }
    choose(.fill)
    early = kept
  }

  /// Takes back the last letter. Returns false if there is none.
  func deleteEarly() -> Bool {
    guard early?.letters.isEmpty == false else { return false }
    early?.letters.removeLast()
    typedEarly = .now
    return true
  }

  /// Something else was pressed or clicked, so nothing of it is meant any more.
  func forgetEarly() { (early, typedEarly) = (nil, .distantPast) }

  /// Somebody is still in the middle of a word that nothing came of.
  var isStillTypingEarly: Bool { Date.now.timeIntervalSince(typedEarly) < EarlyTyping.pause }

  /// Blanks were found, or every page was looked through. The first one that can be written in gets what was typed.
  func useEarly() {
    guard let waiting = early else { return }
    guard !waiting.isLost else { return early = nil }
    guard isReadyForBlank else { return forgetEarly() }
    guard let first = firstToWrite() else {
      // Only once nothing is left to look through can nobody say any more that one will come.
      if lookedThrough.isEmpty, unreadForms.isEmpty { early = nil }
      return
    }
    forgetEarly()
    goToBlank(first)
    if !waiting.letters.isEmpty { desk?.insert(waiting.letters) }
  }

  /// The first blank that waits and is written in, from the page in view on. Never a line to sign, and never one of
  /// somebody else.
  private func firstToWrite() -> BlankPlace? {
    let all = allBlanks
    let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
    let start = all.firstIndex { (packet.index(of: $0.place.page) ?? 0) >= page } ?? all.count
    return (all[start...] + all[..<start]).first {
      $0.blank.kind != .tick && $0.blank.kind != .signature && waits($0.blank, at: $0.place)
    }?.place
  }
}
