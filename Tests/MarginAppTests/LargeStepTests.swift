import CoreGraphics
import Foundation
import MarginUI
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
