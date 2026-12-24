import CoreGraphics
import DeskKit
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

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
    model.messages.all.first { $0.message.action == action }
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
    model.messages.end(try #require(message(anyway, in: model)).id, .action)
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
    model.hiding = Hiding(
      found: model.packet.pages.enumerated().flatMap { index, page in
        (0..<4).map { row in
          let area = CGRect(x: 72, y: CGFloat(696 - row * 40), width: 190, height: 14)
          return PrivatePlace(
            kind: .email, place: FoundPlace(page: page.id, areas: [area], text: "person\(index)x\(row)@example.com"))
        }
      }, progress: nil)
    model.hideWhatWasFound()
    #expect(model.largeStep != nil && model.heldDetailCount == 0, "it is being worked out")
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
}
