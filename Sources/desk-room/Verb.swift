import Foundation

/// Everything that a person in the room can do.
enum Verb: String, CaseIterable {
  case look, read, listen
  case tap, doubletap, rightclick, hover, drag, scroll
  case type, key
  case menus, menu, choose, pick, save, cancel, send
  case desktop, open, drop
  case wait, leave

  init?(_ word: String) {
    self.init(rawValue: word == "click" ? "tap" : word)
  }

  static let all = """
    You can:
    look | read X Y | tap X Y | doubletap X Y | rightclick X Y | hover X Y | drag X1 Y1 X2 Y2
    scroll down|up little|page|far | type "words" | key Enter (also Escape, Tab, Backspace, Up, cmd+z ...)
    menus | menu File | choose "File > Open…" | desktop | open "a file" | drop "a file" X Y | wait SECONDS | leave
    """

  /// How many words it needs.
  var least: Int {
    switch self {
    case .read, .listen, .tap, .doubletap, .rightclick, .hover: 2
    case .drag: 4
    case .drop: 3
    case .scroll, .type, .key, .menu, .choose, .pick, .open, .wait, .send: 1
    case .look, .menus, .save, .cancel, .desktop, .leave: 0
    }
  }

  /// It changes nothing, so it goes on while something waits for an answer.
  var isOnlyLooking: Bool { [.look, .read, .listen, .wait].contains(self) }

  /// What it takes a person, besides looking and typing.
  var seconds: Double {
    switch self {
    case .look, .read, .listen, .wait, .leave: 0
    case .tap, .rightclick, .key, .cancel: 1.2
    case .doubletap, .desktop, .menu, .menus: 1.6
    case .hover, .choose, .pick, .save, .open, .send: 2.4
    case .drag, .drop: 3
    case .scroll, .type: 0.6
    }
  }

  /// What belongs to it, and what was said aloud meanwhile.
  func split(_ words: [String], files: [URL]) -> (own: [String], remark: String) {
    var own = 0
    let isNumber = { (word: String) in Double(word) != nil }
    switch self {
    case .leave, .look, .menus, .cancel, .desktop: own = 0
    case .drag: own = words.prefix(while: isNumber).count / 2 * 2
    case .drop: own = min((words.firstIndex(where: isNumber) ?? words.count) + 2, words.count)
    case .scroll: own = words.count > 1 && ["little", "page", "far"].contains(words[1]) ? 2 : min(1, words.count)
    case .pick:
      let names = files.flatMap { [$0.lastPathComponent, $0.deletingPathExtension().lastPathComponent] }
      own = max(words.prefix { word in names.contains { Question.isSame($0, word) } }.count, 1)
    case .open: own = words.count > 2 && words[1] == "in" ? 3 : 1
    default: own = max(least, self == .save ? 1 : 0)
    }
    own = min(own, words.count)
    return (Array(words.prefix(own)), words.dropFirst(own).joined(separator: " "))
  }
}
