import Foundation
import MarginCore
import MarginUI

// What a copy is called when it goes out. The name of a document can say what is blacked out in it.

/// What the copy in the last look is called.
struct NameInQuestion: Equatable {
  /// What the name of the document says that is blacked out in it.
  let says: [String]
  /// What it is called without that.
  let proposed: String
  /// What stands in the field.
  var typed: String
  /// What the copy goes out as.
  var now: CopyName
  /// Somebody has given it a name.
  var isTyped = false
}

/// What somebody has typed as the name of a copy, and which pages that was for.
struct TypedName {
  let pages: Set<Page.ID>
  /// What they were called otherwise. Whoever changes that meanwhile means the new one.
  let usual: String
  let text: String
}

extension LookName {
  init(_ name: NameInQuestion) {
    self.init(says: name.says, text: name.typed, proposed: name.proposed, stillSays: name.now.says)
  }
}

extension DocumentModel {
  /// What the document or a part of it is called, whether or not that says something that is blacked out.
  var usualName: String {
    guard let sendingOnly else { return name }
    return picking == nil ? Words.current.look.part(name, numbers(of: sendingOnly)) : nameOfPicked
  }

  /// What the copy in the last look is called when it goes out.
  func outgoingName(of copy: CheckedCopy) -> CopyName { naming.map(\.now) ?? proposedName(of: copy) }

  /// What a copy is called unless somebody types something else. It never says what is blacked out, and says that
  /// something is, so that nobody takes one version for the other: neither who sends it nor who gets it.
  func proposedName(of copy: CheckedCopy) -> CopyName {
    let words = Words.current.look
    let clean = copy.hidden.cleaned(usualName, orElse: words.nameless)
    // The name that somebody gave to the pages they picked is theirs.
    let isGiven = sendingOnly != nil && picking?.name?.contains { !$0.isWhitespace } == true
    var name = clean
    if copy.report.blackAreas > 0, !isGiven, !clean.text.hasSuffix(words.nameOfBlackedOut) {
      // What is too long for a file is cut off at its end, and this must never be.
      let ended = copy.hidden.name(
        clean.text.prefix(Self.longestName).trimmingCharacters(in: .whitespaces) + words.nameOfBlackedOut)
      // Somebody may have blacked out one of these words.
      if ended.says.isEmpty { name = ended }
    }
    return isAnotherVersion(copy, name) ? numbered(name, for: copy) : name
  }

  private static let longestName = 100

  /// Whether something else went out under this name before.
  private func isAnotherVersion(_ copy: CheckedCopy, _ name: CopyName) -> Bool {
    handedOver[name.text].map { !$0.showTheSame(as: copy.pages) } ?? false
  }

  private func numbered(_ name: CopyName, for copy: CheckedCopy) -> CopyName {
    let base = String(name.text.prefix(Self.longestName + Words.current.look.nameOfBlackedOut.count))
    let names = (2...99).lazy.map { copy.hidden.name("\(base) \($0)") }
    // A number can be blacked out too.
    return names.first { $0.says.isEmpty && !self.isAnotherVersion(copy, $0) } ?? name
  }

  /// Begins with the name that is proposed, once the copy is there. If the copy was made again it goes on with the one
  /// that was typed, which is looked at anew: more may be blacked out by now. So it does if the last look had led to
  /// something that was missing, and the same pages go out now.
  func beginNaming(_ copy: CheckedCopy) {
    if let name = nameToGoOnWith, name.pages != Set(copy.pages.map(\.id)) || name.usual != usualName {
      nameToGoOnWith = nil
    }
    let typed = naming.map { $0.isTyped ? $0.typed : nil } ?? nameToGoOnWith?.text
    let says = copy.hidden.name(usualName).says
    // What goes to the printer is no file. Its name is only said if there is something to say about it.
    guard aim != .print || !says.isEmpty else { return naming = nil }
    let proposed = proposedName(of: copy)
    naming = NameInQuestion(says: says, proposed: proposed.text, typed: proposed.text, now: proposed)
    nameToGoOnWith = nil
    if let typed { nameCopy(typed) }
  }

  /// Somebody gives the copy in the last look another name. It is theirs to say what they like in it, and they are told
  /// what it says.
  func nameCopy(_ text: String) {
    guard let checked, let naming, naming.typed != text else { return }
    let name = LookName.withoutEnding(text)
    self.naming?.typed = text
    self.naming?.isTyped = !name.isEmpty
    self.naming?.now = name.isEmpty ? proposedName(of: checked) : checked.hidden.name(name)
  }

  /// What a copy may be called, for whoever can't wait until pages were read: a page that is being dragged out, or the
  /// Mac's window for a new folder. While nobody has read what is under some black it is *Document*, because it may be the
  /// name.
  func cleaned(_ name: String) -> CopyName {
    Hidden.cleaned(name, in: packet, orElse: Words.current.look.nameless, sorted: Telling.wordsNow)
  }
}
