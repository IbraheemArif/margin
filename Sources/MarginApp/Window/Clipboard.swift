import AppKit
import MarginCore
import MarginUI

// Cut, Copy and Paste in a document: the words that are selected, or marks.

extension DocumentWindowController {
  /// Only this app understands marks, on a page of the same document or another one.
  static let marks = NSPasteboard.PasteboardType(
    (Bundle.main.bundleIdentifier ?? "margin") + ".marks")
  private static let mostBytes = 50_000_000

  @objc func copy(_ sender: Any?) {
    guard let model else { return }
    if model.hasSelectedWords {
      model.withSelectedText { [clipboard] text in
        guard !text.isEmpty else { return }
        Self.empty(clipboard)
        clipboard.setString(text, forType: .string)
      }
    } else {
      let marks = model.marksToCopy
      guard !marks.isEmpty, let data = try? JSONEncoder().encode(marks) else { return }
      Self.empty(clipboard)
      clipboard.setData(data, forType: Self.marks)
    }
  }

  @objc func cut(_ sender: Any?) {
    guard let model, !model.hasSelectedWords, !model.marksToCopy.isEmpty else { return }
    copy(sender)
    model.delete(model.movableMarks)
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

  /// What is copied stays on this Mac. Without saying so, macOS would hand it to the person's other
  /// devices.
  private static func empty(_ clipboard: NSPasteboard) {
    clipboard.prepareForNewContents(with: .currentHostOnly)
  }
}

extension DocumentModel {
  /// The marks that are selected and can go to another page, without what was under black areas. It is
  /// the words of this one.
  var marksToCopy: [Mark] {
    pickedMarks.map(\.mark).filter(\.canBeMoved).map { mark in
      guard let blackout = mark.blackout else { return mark }
      return .blackout(blackout.area)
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
      for var twin in marks.map(\.twin).moved(
        by: CGSize(width: shift, height: -shift), on: page.size)
      {
        if let blackout = twin.blackout {
          let words = texts.words(on: page)
          twin = .blackout(blackout.area, text: WordRange.text(under: blackout.area, in: words))
        }
        try packet.add(twin, to: page.id, during: gesture)
        pasted.append(twin.id)
      }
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
