import CoreGraphics
import DeskKit
import Foundation
import MarginUI
import PDFKit
import Testing
import os

@testable import MarginApp
@testable import MarginCore
@testable import PrivateStore

/// Blacking out thousands of places is worked out aside. Whoever answers a question meanwhile that lets a file go has
/// asked for the black before, and nothing may leave without it.
@MainActor
@Suite("A large step and what leaves meanwhile", .serialized)
struct LargeStepTests {
  /// Blacks something out on a page as soon as somebody can't wait for it, and never by itself.
  private func begin(on page: Page.ID, in model: DocumentModel) {
    model.largeStep = LargeStep(task: Task {}) { [weak model] in
      model?.blackOut([Cover(area: CGRect(x: 70, y: 695, width: 400, height: 20), text: "Nora Ellis")], on: page)
    }
  }

  private func message(_ action: String, in model: DocumentModel) -> Notice? {
    model.messages.all.first { [$0.message.action, $0.message.otherAction].contains(action) }
  }

  @Test("Try again makes another last look instead of writing a copy without it")
  func tryAgain() async throws {
    let desk = try HiddenDesk(.printedName)
    let (model, look) = (desk.model, Words.current.look)
    model.send(aim: .save, only: [desk.page(1).id])
    try await desk.until("the last look") { model.copyToSend != nil }
    model.save(to: desk.folder.appending(path: "Nowhere/Out.pdf"), as: SaveChoice(size: .smaller))
    model.closeSheet()
    try await desk.until("that it couldn't be written") { message(look.tryAgain, in: model) != nil }
    begin(on: desk.page(0).id, in: model)
    model.messages.end(try #require(message(look.tryAgain, in: model)).id, .action)
    #expect(model.largeStep == nil && model.heldDetailCount == 1 && model.sheet == .lastLook(.working))
    try await desk.until("what it says now") { model.copyToSend != nil }
    #expect(model.copyToSend?.stillSays.isEmpty == false)
    await desk.close()
  }

  @Test("Split anyway writes no file that was made before it")
  func splitAnyway() async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    try await desk.hide()
    let folder = desk.folder.appending(path: "Parts")
    let anyway = Words.current.splitting.splitAnyway
    model.split(.every(1), to: folder)
    try await desk.until("the question") { message(anyway, in: model) != nil }
    begin(on: desk.page(1).id, in: model)
    model.messages.end(try #require(message(anyway, in: model)).id, .otherAction)
    #expect(model.largeStep == nil && model.heldDetailCount == 2 && model.splitting == nil)
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    await desk.close()
  }
}

/// A book with four addresses on each page, all of them found, and more of them than are blacked out on the spot.
@MainActor
private enum LongBook {
  static let pages = 150
  static let count = pages * 4
  static let sentence = "the kettle was mended twice"

  static func data() throws -> Data {
    try CoverDesk.pdf(
      (0..<pages).map { page in
        (0..<4).map { row in ("person\(page)x\(row)@example.com", 72, CGFloat(700 - row * 40)) } + [(sentence, 72, 500)]
      })
  }

  /// As if *Find private* had just found them, and then the button is pressed.
  static func pressBlackOut(_ model: DocumentModel) {
    model.hidingPages = Dictionary(uniqueKeysWithValues: model.packet.pages.map { ($0.id, $0) })
    model.hiding = .showing(
      model.packet.pages.enumerated().flatMap { index, page in
        (0..<4).map { row in
          let area = CGRect(x: 72, y: CGFloat(696 - row * 40), width: 190, height: 14)
          return PrivatePlace(
            kind: .email, place: FoundPlace(page: page.id, areas: [area], text: "person\(index)x\(row)@example.com"))
        }
      }, in: model)
    model.hideWhatWasFound()
    #expect(
      model.largeStep != nil && model.heldDetailCount == 0 && model.hiding?.isGoing == true, "it is being worked out")
  }
}

extension LargeStepTests {
  /// What somebody can do while the black they asked for is still being worked out.
  enum Next: String, CaseIterable, Sendable {
    case nothing, select, letter, note, date, stamp, pickPages, numbers, watermark, escape, findPrivate, blackOutAgain,
      revert
  }

  private func press(_ next: Next, in model: DocumentModel) {
    switch next {
    case .nothing: break
    case .select: model.choose(nil)
    case .letter: #expect(model.choose(letter: "t"))
    case .note: model.press(.tool(.note))
    case .date: model.press(.tool(.date))
    case .stamp: model.press(.tool(.stamp))
    case .pickPages: model.press(.pickPages)
    case .numbers: model.press(.numbers)
    case .watermark: model.press(.watermark)
    case .escape: model.endHiding()
    case .findPrivate: model.press(.tool(.findPrivate))
    case .blackOutAgain: model.hideWhatWasFound()
    case .revert: model.askToRevert()
    }
  }

  @Test(
    "What was asked to be black is black, whatever is pressed next, and Undo takes all of it back",
    arguments: Next.allCases)
  func whateverIsPressedNext(_ next: Next) async throws {
    let desk = try CoverDesk(LongBook.data())
    let model = desk.model
    LongBook.pressBlackOut(model)
    press(next, in: model)
    try await desk.until("the black") { model.largeStep == nil }
    #expect(model.heldDetailCount == LongBook.count && model.hiding == nil)
    if next == .revert {
      #expect(model.sheet == .revert)
      model.closeSheet()
    }
    // It leaves with a page of its own.
    let page = desk.page(7).id
    model.send(aim: .save, only: [page])
    try await desk.until("the last look") { model.sheet != .lastLook(.working) }
    let text = model.copyToSend.flatMap { PDFDocument(data: $0.data)?.string }
    #expect(text?.contains("person7x") == false)
    model.leaveSheet()
    if next == .numbers || next == .watermark {
      // The copy has them, because the pages showed them. That was a step of its own.
      #expect(model.packet.undoName == (next == .numbers ? "Add Page Numbers" : "Add Watermark"))
      model.undo()
    }
    model.undo()
    try await desk.until("nothing black") { model.largeStep == nil }
    #expect(model.heldDetailCount == 0 && !model.packet.canUndo)
    await desk.close()
  }

  @Test("Whoever looks for private details again meanwhile looks at pages with the black on them")
  func lookingAgain() async throws {
    let desk = try CoverDesk(LongBook.data())
    let model = desk.model
    LongBook.pressBlackOut(model)
    model.endHiding()
    model.beginHiding()
    #expect(model.heldDetailCount == LongBook.count && model.hidingPages[desk.page(3).id]?.blackoutCount == 4)
    try await desk.until("what is left") { model.hiding?.progress == nil }
    #expect(model.hiding?.found.contains { $0.kind == .email } != true)
    await desk.close()
  }

  @Test("The notes say the same whether the words under black were worked out aside or not")
  func wordsWorkedOutAside() async throws {
    let blank: (CGContext) -> Void = { $0.fill(CGRect(x: 300, y: 20, width: 2, height: 2)) }
    let desk = try CoverDesk(CoverDesk.drawn(Array(repeating: blank, count: 3)), name: "Typed")
    let model = desk.model
    let pages = (0..<3).map { desk.page($0).id }
    let paper = desk.page(0)
    // Something typed on each page, and something black there already.
    model.change {
      for page in pages {
        try $0.add(.text("Nora Ellis", at: CGPoint(x: 100, y: 700), on: paper, size: 12), to: page)
        try $0.add(
          .blackout(CGRect(x: 20, y: 20, width: 40, height: 10), text: "12 May 1990", reason: "date"), to: page)
      }
    }
    // Over what was typed, over words with a line break, a tab and loose signs in them, and over nothing that is known.
    let texts: [String?] = ["Acme\u{0009}Ltd,\n Leeds", "QQ 12 34 56 C", nil, " - ", "Nora Ellis"]
    model.change(many: 1_200) { packet in
      let gesture = Packet.Gesture()
      for index in 0..<1_200 {
        let area = CGRect(x: 90 + index % 40 * 3, y: 640 + index / 40 % 10 * 8, width: 30, height: 7)
        try packet.add(.blackout(area, text: texts[index % 5]), to: pages[index % 2], during: gesture)
      }
    } then: { _ in
    }
    #expect(model.largeStep != nil)
    try await desk.until("the black") { model.largeStep == nil }
    #expect(model.heldDetailCount == 1_203 && model.wordsAside == nil)
    for page in try pages.map({ try #require(model.page($0)) }) {
      let notes = try #require(model.known[page.id]?.held)
      #expect(notes.facts == model.heldFacts(on: page))
      #expect(notes.facts.count == page.blackoutCount)
    }
    #expect(model.known[pages[0]]?.held?.facts.contains { $0.detail?.contains("Nora Ellis") == true } == true)
    await desk.close()
  }

  @Test("Other pages in the place of these are never written over by a step that was about these")
  func otherPages() async throws {
    let desk = try CoverDesk(LongBook.data())
    let model = desk.model
    LongBook.pressBlackOut(model)
    let step = try #require(model.largeStep)
    let other = Packet(try SourceFile(contents: CoverDesk.pdf([[("Another paper", 72, 700)]]), from: desk.folder))
    model.showChange(model.replacePages(with: other), moves: false)
    #expect(model.largeStep == nil)
    await step.task.value
    #expect(model.packet.pages.map(\.id) == other.pages.map(\.id) && model.heldDetailCount == 0)
    await desk.close()
  }
}

/// Presses a key once, at the moment when what is here has been written down and the window doesn't know it yet.
private final class LateKey: Sendable {
  private let state = OSAllocatedUnfairLock<(@MainActor @Sendable () -> Void)?>(initialState: nil)

  func press(_ press: @escaping @MainActor @Sendable () -> Void) { state.withLock { $0 = press } }

  func wrote(_ kind: Kind, _ step: WriteStep) {
    guard kind == .document, step == .renamed else { return }
    let press = state.withLock { press in
      defer { press = nil }
      return press
    }
    if let press { DispatchQueue.main.async { MainActor.assumeIsolated { press() } } }
  }
}

extension WindowTests {
  @Test("Return blacks out what was found, and the next key takes nothing of it away", arguments: ["t", "\u{1B}"])
  func keysAfterBlackOut(_ key: String) async throws {
    try await Desk.work(.nothing) { desk in
      let (hand, file) = (desk.hand, try desk.files.add(LongBook.data(), named: "Book.pdf"))
      try #require(hand.open(file))
      let model = desk.model
      model.beginHiding()
      try #require(hand.wait(120) { model.hiding?.progress == nil })
      let count = try #require(model.hiding).covered.areaCount
      try #require(count > DocumentModel.mostAtOnce)
      hand.press(.enter)
      if key == "t" { hand.type(key) } else { hand.press(.escape) }
      #expect(hand.wait(20) { model.heldDetailCount == count } && model.hiding == nil)
      #expect(model.tool == (key == "t" ? .text : nil))
    }
  }

  @Test(
    "A window that is closed, or an app that quits, while the black is worked out keeps it", arguments: [true, false])
  func closingAtOnce(isQuitting: Bool) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(LongBook.data(), named: "Book.pdf")
      let first = shelf.sit()
      try #require(first.hand.open(file))
      LongBook.pressBlackOut(first.model)
      if !isQuitting { first.hand.close() }
      #expect(first.quit())
      let second = shelf.sit()
      try #require(second.hand.open(file))
      #expect(second.model.heldDetailCount == LongBook.count)
      #expect(second.quit())
    }
  }

  @Test(
    "A large Undo while earlier work comes back belongs to what is put away, and that work comes whole",
    arguments: [nil, 10])
  func undoWhileEarlierWorkComes(_ fewerPages: Int?) async throws {
    try await Shelf.work { shelf in
      let (late, usual) = (LateKey(), shelf.place.options.step)
      shelf.place.options.step = { kind, step in
        try usual(kind, step)
        late.wrote(kind, step)
      }
      let file = try shelf.files.add(LongBook.data(), named: "Book.pdf")
      let first = shelf.sit()
      try #require(first.hand.open(file))
      if let fewerPages { first.model.delete(pages: first.model.packet.pages.dropFirst(fewerPages).map(\.id)) }
      let black = Mark.blackout(CGRect(x: 60, y: 494, width: 300, height: 22), text: LongBook.sentence)
      first.model.add(black, to: first.model.packet.pages[0].id)
      let count = first.model.packet.pages.count
      #expect(first.waitUntilKept() && first.quit())

      let second = shelf.sit()
      Settled.asksAboutWork = true
      second.app.application(NSApplication.shared, open: [file])
      try #require(second.hand.press("Start fresh") && second.hand.wait(30) { second.hand.controller.model != nil })
      let (model, hand) = (second.model, second.hand)
      try #require(hand.wait(30) { model.earlier.count == 1 })
      LongBook.pressBlackOut(model)
      try #require(hand.wait(60) { model.heldDetailCount == LongBook.count } && second.waitUntilKept(60))
      var isPressed = false
      late.press { [weak model] in
        guard let model else { return }
        isPressed = model.heldDetailCount == LongBook.count
        // Undo, on a Mac that takes its time for it, so that the other work is there before this is done.
        model.change(many: LongBook.count) { packet in
          Thread.sleep(forTimeInterval: 1)
          _ = packet.undo()
        } then: { _ in
        }
      }
      model.goBack(to: model.earlier[0])
      #expect(hand.wait(60) { hand.boxes().contains(black.id) } && isPressed)
      hand.settle(2)
      #expect(hand.boxes().contains(black.id) && model.heldDetailCount == 1 && model.packet.pages.count == count)
      #expect(second.waitUntilKept(60) && second.quit())
      #expect(try shelf.isKept(black.id))

      Settled.asksAboutWork = false
      let third = shelf.sit()
      try #require(third.hand.open(file))
      #expect(third.model.heldDetailCount == 1 && third.model.packet.pages.count == count)
      #expect(third.quit())
    }
  }
}
