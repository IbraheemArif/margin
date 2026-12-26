import AppKit
import MarginCore
import MarginUI

// Cut, Copy and Paste in a document: the words that are selected, or marks.

extension DocumentWindowController {
  /// Only this app understands marks, on a page of the same document or another one.
  static let marks = NSPasteboard.PasteboardType(
    (Bundle.main.bundleIdentifier ?? "margin") + ".marks")
  private static let mostBytes = 50_000_000

  @objc func copyAllMarks(_ sender: Any?) {
    model?.finishLargeStep()
    guard let model, !model.marksAsText.isEmpty else { return }
    clipboard.emptyForThisMac()
    clipboard.setString(model.marksAsText, forType: .string)
    model.say(Words.current.index.copied, id: "copied")
  }

  @objc func copy(_ sender: Any?) {
    guard let model else { return }
    // What was asked to be black is black before anything gets out.
    model.finishLargeStep()
    if model.hasSelectedWords {
      model.withSelectedText { [clipboard] text in
        guard !text.isEmpty else { return }
        clipboard.emptyForThisMac()
        clipboard.setString(text, forType: .string)
      }
    } else {
      let marks = model.marksToCopy
      guard !marks.isEmpty, let data = try? JSONEncoder().encode(marks) else { return }
      clipboard.emptyForThisMac()
      clipboard.setData(data, forType: Self.marks)
    }
  }

  /// The words under the selection, in rows and columns. Numbers and Excel make a table of it.
  @objc func copyAsTable(_ sender: Any?) {
    guard let model else { return }
    model.finishLargeStep()
    let parts = model.selectedLetters
    guard !parts.isEmpty else { return }
    Task { [clipboard] in
      var tables: [String] = []
      // Also on pages between that nobody has looked at yet.
      for (page, letters) in parts {
        let text = await model.texts.text(of: page)
        let black = model.blackAreas(onRead: page)
        let areas = text.areas(of: letters, except: black)
        let words = text.visibleWords(except: black).filter { word in
          areas.contains { $0.insetBy(dx: -1, dy: -1).contains(CGPoint(x: word.area.midX, y: word.area.midY)) }
        }
        tables.append(TableText.text(of: words.map { PageWord($0.text, in: $0.area, line: 0) }))
      }
      let table = tables.filter { !$0.isEmpty }.joined(separator: "\n")
      guard !table.isEmpty else { return }
      clipboard.emptyForThisMac()
      clipboard.setString(table, forType: .string)
      clipboard.setString(table, forType: .tabularText)
      model.say(Words.current.splitting.tableCopied, id: "copied")
    }
  }

  @objc func cut(_ sender: Any?) {
    model?.finishLargeStep()
    guard let model, !model.hasSelectedWords, !model.marksToCopy.isEmpty else { return }
    // As with Delete, the first press only goes there if nobody sees it, and the keys may still be down from it.
    if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
    if model.showWhatWouldGo() { return }
    let marks = model.marksToCopy.map(\.id)
    copy(sender)
    model.delete(marks)
  }

  @objc func paste(_ sender: Any?) {
    // Another app can put anything there, so it is checked like a file from a stranger.
    guard let model, let data = clipboard.data(forType: Self.marks), data.count < Self.mostBytes,
      let marks = try? JSONDecoder().decode([Mark].self, from: data)
    else { return }
    model.paste(marks)
  }

  var canCopy: Bool { model.map { $0.hasSelectedWords || !$0.marksToCopy.isEmpty } ?? false }
  var canCut: Bool { model.map { !$0.marksToCopy.isEmpty } ?? false }
  var canPaste: Bool { clipboard.availableType(from: [Self.marks]) != nil }
}

extension NSPasteboard {
  /// What is copied stays on this Mac. Without saying so, macOS would hand it to the person's other
  /// devices.
  func emptyForThisMac() { prepareForNewContents(with: .currentHostOnly) }
}

extension NSTextView {
  /// Copies the words that are selected, in the same way.
  fileprivate func copyForThisMac() {
    let words = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }.map((string as NSString).substring(with:))
    guard !words.isEmpty else { return }
    let controller = window?.windowController as? DocumentWindowController
    let clipboard = controller?.clipboard ?? .general
    clipboard.emptyForThisMac()
    clipboard.setString(words.joined(separator: "\n"), forType: .string)
  }

  fileprivate func cutForThisMac() {
    guard isEditable, selectedRange().length > 0 else { return }
    copyForThisMac()
    // Like typing over them with nothing, so that everyone hears of it who hears of typing.
    insertText("", replacementRange: selectedRange())
  }
}

/// Every menu and every key with Command goes through here, on its way to whoever has the keyboard.
///
/// The Mac's own Copy in a text doesn't say that the words have to stay on this Mac. And letters are taken by more than
/// one kind of view, some of which macOS makes by itself. So Copy and Cut are done here for all of them.
package final class Application: NSApplication {
  package override func sendAction(_ action: Selector, to target: Any?, from sender: Any?) -> Bool {
    Self.copies(action, in: target ?? self.target(forAction: action, to: nil, from: sender))
      || super.sendAction(action, to: target, from: sender)
  }

  /// A document that is read aloud goes on while the keyboard is in a field, which only knows about its own words.
  package override func target(forAction action: Selector, to target: Any?, from sender: Any?) -> Any? {
    if target == nil, action == #selector(NSTextView.stopSpeaking(_:)),
      let window = windows.lazy.compactMap({ $0.windowController as? DocumentWindowController }).first,
      window.voice.isSpeaking
    {
      return window
    }
    return super.target(forAction: action, to: target, from: sender)
  }

  /// Returns false for everything that isn't Copy or Cut in a text, and for passwords, which can't be copied at all.
  package static func copies(_ action: Selector, in target: @autoclosure () -> Any?) -> Bool {
    let isCut = action == #selector(NSText.cut(_:))
    guard isCut || action == #selector(NSText.copy(_:)), let text = target() as? NSTextView,
      !(text.delegate is NSSecureTextField)
    else { return false }
    if isCut { text.cutForThisMac() } else { text.copyForThisMac() }
    return true
  }
}

extension DocumentModel {
  /// The marks that are selected and can go to another page, without what is under black areas: every app can read the
  /// clipboard. The black itself doesn't say what it covers there, and a text that lies under it stays where it is.
  var marksToCopy: [Mark] {
    pickedMarks.filter { page, mark in mark.canBeMoved && !page.isCovered(mark) }.map { _, mark in
      guard let blackout = mark.blackout else { return mark }
      return Mark(.blackout(Blackout(blackout.area)), id: mark.id)
    }
  }

  /// Puts marks on the page that is in view, where they were on theirs.
  func paste(_ marks: [Mark]) {
    let marks = marks.filter(\.canBeMoved)
    guard let page = currentPage.flatMap({ page($0) }), !marks.isEmpty else { return }
    endTyping()
    // Not exactly over the same marks, where nobody would see that there are two.
    var shift: CGFloat = 0
    let here = Set(page.marks.map { Place($0.frame) })
    while marks.contains(where: { here.contains(Place($0.frame.offsetBy(dx: shift, dy: -shift))) }),
      shift < 400
    {
      shift += 12
    }
    let gesture = Packet.Gesture()
    var pasted: [Mark.ID] = []
    let isDone = change { packet in
      for twin in marks.map(\.twin).moved(
        by: CGSize(width: shift, height: -shift), on: page.size)
      {
        try packet.add(twin, to: page.id, during: gesture)
        pasted.append(twin.id)
      }
      // Also on a page that nobody has read yet, which is read first then.
      try lookUnder(pasted, in: &packet, during: gesture)
    }
    guard isDone else { return }
    if tool != nil { choose(nil) }
    wordSelection = nil
    selectedMarks = Set(pasted)
    desk?.handChanged()
    desk?.reveal(
      page.id, pickedMarks.reduce(CGRect.null) { $0.union($1.mark.frame) }, isGentle: true)
  }

  private struct Place: Hashable {
    let (x, y, width, height): (Int, Int, Int, Int)

    init(_ frame: CGRect) {
      let frame = frame.standardized
      func whole(_ value: CGFloat) -> Int { value.isFinite ? Int(min(max(value, -1e6), 1e6)) : 0 }
      (x, y) = (whole(frame.minX), whole(frame.minY))
      (width, height) = (whole(frame.width), whole(frame.height))
    }
  }
}
