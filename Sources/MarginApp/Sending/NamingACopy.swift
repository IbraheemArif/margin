import Foundation
import MarginCore
import MarginUI

// What a copy is called when it goes out. The name of a document can say what is blacked out in it.

/// What a copy is called whose document has a name that says something that is blacked out in it.
struct NameInQuestion: Equatable {
  /// What the name of the document says.
  let says: [String]
  /// What it is called without that.
  let proposed: String
  /// What stands in the field.
  var typed: String
  /// What the copy goes out as.
  var now: CopyName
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
  func outgoingName(of copy: CheckedCopy) -> CopyName {
    naming.map(\.now) ?? copy.hidden.cleaned(usualName, orElse: Words.current.look.nameless)
  }

  /// Somebody gives the copy in the last look another name. It is theirs to say what they like in it, and they are told
  /// what it says.
  func nameCopy(_ text: String) {
    guard let checked, naming != nil else { return }
    let isEmpty = !text.contains { !$0.isWhitespace }
    naming?.typed = text
    naming?.now =
      isEmpty
      ? checked.hidden.cleaned(usualName, orElse: Words.current.look.nameless)
      : checked.hidden.name(text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// What a copy may be called, for whoever can't wait until pages were read: a page that is being dragged out, or the
  /// Mac's window for a new folder. While nobody has read what is under some black it is *Document*, because it may be the
  /// name.
  func cleaned(_ name: String) -> CopyName {
    Hidden.cleaned(
      name, in: packet, orElse: Words.current.look.nameless,
      isRead: { id in self.page(id).map(self.texts.isRead) ?? false }, sorted: Telling.wordsNow)
  }
}
