import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import SwiftUI
import Testing

@testable import MarginApp

/// The last look does the next step. What leaves afterwards is only ever a copy that was looked at after it.
@MainActor
struct NextStepTests {
  private func look(_ desk: HiddenDesk) async throws -> LookState {
    try await desk.until("the last look") { desk.model.sheet != nil && desk.model.sheet != .lastLook(.working) }
    guard case .lastLook(let state) = desk.model.sheet else { throw CancellationError() }
    return state
  }

  @Test("One press blacks out there too, and the next copy says it nowhere", arguments: HiddenCase.allCases)
  func blackOutThereToo(_ what: HiddenCase) async throws {
    let desk = try HiddenDesk(what)
    let model = desk.model
    try await desk.hide()
    let page3 = desk.page(2).marks
    model.send(aim: .send)
    let state = try await look(desk)
    let first = try #require(model.copyToSend, "\(state)")
    #expect(first.stillSays.isEmpty == (what.told != .stillWritten))
    if case .attention(_, _, let steps) = state, steps.first == .blackOut {
      model.goOn(with: .blackOut)
      // From this moment on the first one is gone, also while the second is made.
      #expect(model.copyToSend == nil && model.sheet == .lastLook(.working))
      _ = try await look(desk)
    } else {
      #expect(what.told != .stillWritten, "\(state)")
    }
    let copy = try #require(model.copyToSend)
    #expect(copy.stillSays.isEmpty)
    #expect(desk.page(2).marks == page3, "nothing else is covered")
    if what.told != .nothing, what.told != .unread {
      var outcome = Outcome()
      outcome.copies = [copy.data]
      #expect(!outcome.says(what.secret))
    }
    // Nothing has gone anywhere because of that.
    #expect(model.sentAt == nil && !model.outbox.hasFiles)
    let name = model.outgoingName(of: copy)
    #expect(name.says.isEmpty && !name.text.contains(what.secret), "\(name.text)")
    if copy.report.blackAreas > 0 { #expect(name.text.hasSuffix(", blacked out"), "\(name.text)") }
    if first.id != copy.id {
      // It was one step.
      model.leaveSheet()
      model.undo()
      model.send(aim: .send)
      _ = try await look(desk)
      #expect(model.copyToSend?.stillSays.isEmpty == false)
    }
    await desk.close()
  }

  @Test("The page that still says it can be left out from there, and only that one")
  func leavingItOut() async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    try await desk.hide()
    model.send(aim: .save)
    guard case .attention(let rows, _, let steps) = try await look(desk) else { throw CancellationError() }
    #expect(steps == [.blackOut, .leaveOut(page: 2)])
    // As long as it can be read somewhere, nobody says that it is gone.
    #expect(rows.contains(LookRow("Blacked out", "1 area")))
    let second = desk.page(1).id
    model.nameCopy("For the bank")
    model.goOn(with: .leaveOut(page: 2))
    guard case .ready(let after) = try await look(desk) else { throw CancellationError() }
    #expect(model.packet.heldPages.map(\.id) == [second] && model.aim == .save)
    #expect(after.contains(LookRow("Blacked out", "1 area, gone and checked")))
    #expect(after.contains(LookRow("Left out", "Page 2")))
    #expect(model.naming?.now.text == "For the bank", "what was typed isn't typed again")
    #expect(model.copyToSend.flatMap { PDFDocument(data: $0.data) }?.string?.contains("Ellis") == false)
    await desk.close()
  }

  @Test("A page that is too large to go with something black is left out from there, and the others go")
  func tooLarge() async throws {
    let desk = try HiddenDesk(.fileName)
    let model = desk.model
    try await desk.hide()
    let side = CGFloat(14_000)
    _ = model.change { try $0.insert(.blank(CGSize(width: side, height: side)), at: 3) }
    model.send(aim: .send)
    #expect(
      model.sheet
        == .lastLook(
          .failed(
            message: Problem.tooLargeToBlackOut(4).localizedDescription, canRetry: false, step: .leaveOut(page: 4))))
    model.goOn(with: .leaveOut(page: 4))
    guard case .ready(let rows) = try await look(desk) else { throw CancellationError() }
    #expect(rows.contains(LookRow("Left out", "Page 4")) && model.copyToSend?.pages.count == 3)
    await desk.close()
  }

  @Test("Where nobody could look, nobody says that it is gone and checked")
  func unread() async throws {
    let desk = try HiddenDesk(.unreadPage)
    try await desk.hide()
    desk.model.send(aim: .send)
    guard case .ready(let rows) = try await look(desk) else { throw CancellationError() }
    #expect(rows.contains(LookRow("Blacked out", "1 area")))
    #expect(rows.contains { $0.value.isEmpty && $0.needsLook && $0.step == .show(page: 3) })
    await desk.close()
  }

  @Test("The name says that something is black and never what, and a name that says it is told")
  func names() async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    model.send(aim: .send)
    _ = try await look(desk)
    #expect(model.naming?.proposed == "Lease" && model.naming?.says == [])
    model.leaveSheet()

    try await desk.hide()
    try await desk.hideEverywhere()
    model.send(aim: .send)
    _ = try await look(desk)
    let copy = try #require(model.copyToSend)
    #expect(model.outgoingName(of: copy).text == "Lease, blacked out")
    model.nameCopy("For Nora Ellis")
    #expect(model.naming?.now.says == ["Nora Ellis"] && model.naming?.isTyped == true)
    model.nameCopy(" ")
    #expect(model.outgoingName(of: copy).text == "Lease, blacked out" && model.naming?.isTyped == false)

    // Another version never goes out under a name that went out before, and the same one keeps its own.
    model.wasSent(copy.id, of: copy.pages, named: model.outgoingName(of: copy), to: "Mail")
    #expect(model.message?.title == "Your copy was handed to Mail.")
    model.send(aim: .send)
    _ = try await look(desk)
    #expect(model.naming?.proposed == "Lease, blacked out")
    model.leaveSheet()
    model.add(.blackout(CGRect(x: 72, y: 630, width: 60, height: 24)), to: desk.page(0).id)
    model.send(aim: .send)
    _ = try await look(desk)
    #expect(model.naming?.proposed == "Lease, blacked out 2")
    // It is the same name by every route.
    model.leaveSheet()
    model.send(aim: .print)
    try await desk.until("the printer") { !desk.printed.isEmpty }
    #expect(desk.printed.last?.name == "Lease, blacked out 2")
    await desk.close()
  }
}

extension WindowTests {
  @Test("From the last look one press leads to what is missing: the first blank, or the line on page 2")
  func leadingToThePlace() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.settle(0.4)
      // Return is for the large button, although the name can be changed.
      hand.press(.enter)
      let first = try #require(model.activeBlank)
      #expect(model.sheet == nil && first == model.allBlanks.first { model.waits($0.blank, at: $0.place) }?.place)
      #expect(model.typing != nil, "one can type there at once")
    }
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      guard case .lastLook(.attention(let rows, let message, let steps)) = model.sheet else {
        return #expect(Bool(false), "\(model.sheet as Any)")
      }
      #expect(message.replacing("\u{a0}", with: " ") == "Your signature is missing on page 2." && steps == [.sign])
      let row = try #require(rows.first { $0.label == "Signed" })
      // The row only leads there, and signs nothing.
      model.goOn(with: try #require(row.step))
      #expect(model.sheet == nil && model.activeBlank?.page == desk.pages[1].id && desk.marks(1).isEmpty)
    }
  }

  @Test("Blanks that somebody left empty hold nobody up and are still said, and one that was only passed still waits")
  func leftEmptyOnPurpose() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      @MainActor func rows() -> (blanks: LookRow?, questions: String?, message: String) {
        model.send(aim: .send)
        #expect(hand.wait(20) { model.copyToSend != nil })
        defer { model.closeSheet() }
        switch model.sheet {
        case .lastLook(.attention(let rows, let message, _)):
          return (row("Blanks left", in: rows), row("No answer yet", in: rows)?.value, message)
        case .lastLook(.ready(let rows)):
          return (row("Blanks left", in: rows), row("No answer yet", in: rows)?.value, "")
        default: return (nil, nil, "nothing")
        }
      }
      func row(_ label: String, in rows: [LookRow]) -> LookRow? { rows.first { $0.label == label } }
      let first = rows()
      let all = try #require(first.blanks.flatMap { Int($0.value) })
      // As long as it waits, the question whether to tick one box or the other has a row of its own.
      #expect(first.questions == "1 question")
      // Tab only means not now, so all of them still wait.
      model.goThrough()
      model.goOnThrough(using: false)
      model.goOnThrough(using: false)
      #expect(rows().blanks?.value == "\(all)" && rows().blanks?.second == nil)
      // *Leave empty* says that nothing belongs there.
      model.goThrough()
      for _ in 0..<2 { model.leaveEmpty() }
      let some = rows()
      #expect(
        some.blanks?.value == "\(all - 2)" && some.blanks?.second == "2 more that you left empty", "of \(all): \(some)")
      #expect(some.questions == "1 question")
      model.ignore(model.allBlanks.map(\.place).filter { model.isWaiting($0) })
      let rest = rows()
      // The question is one of those that were left empty then, as the margin counts them too.
      #expect(rest.blanks == LookRow("Blanks left", "\(all + 1)", second: "You left them empty"), "\(rest)")
      #expect(rest.questions == nil && rest.message.isEmpty && model.leftEmptyCount() == all + 1)
      // Taken back, they wait again.
      model.undo()
      let back = rows()
      #expect(back.blanks == some.blanks && back.questions == "1 question", "\(back)")
    }
  }

  @Test("The name of the copy is changed in its row, Return takes it, and the file is called so")
  func changingTheName() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.settle(0.4)
      #expect(hand.press("Name of the copy"))
      hand.settle(0.3)
      hand.type("March, for the bank")
      #expect(model.naming?.now.text == "March, for the bank" && model.naming?.isTyped == true)
      let copy = model.copyToSend?.id
      hand.press(.enter)
      hand.settle(0.3)
      #expect(model.copyToSend?.id == copy && hand.shared.isEmpty, "Return only takes the name")
      hand.press(.enter)
      #expect(hand.wait { hand.shared.last?.picker.file.lastPathComponent == "March, for the bank.pdf" })
      hand.shared.last?.picker.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: nil)
    }
  }

  private func files(in folder: URL) -> [String]? { try? FileManager.default.contentsOfDirectory(atPath: folder.path) }

  @Test("Whoever types the ending of the file gets it once", arguments: ["January.pdf", " January.PDF ", "January"])
  func typedEnding(_ typed: String) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = desk.files.folder.appending(path: "Finished")
      try Settled.finished.useNow(folder)
      hand.command("s")
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.settle(0.4)
      #expect(hand.press("Name of the copy"))
      hand.settle(0.3)
      hand.type(typed)
      #expect(model.naming?.typed == typed, "nothing changes under the hand")
      hand.press(.enter)
      hand.settle(0.3)
      #expect(model.naming?.typed.trimmingCharacters(in: .whitespaces) == "January")
      #expect(hand.press("Save in “Finished”"))
      #expect(hand.wait { model.sheet == nil && model.message != nil })
      #expect(files(in: folder) == ["January.pdf"])
    }
  }

  @Test("A name that was typed is still there after the large button has led to what was missing")
  func nameStaysWhileSigning() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = desk.files.folder.appending(path: "Finished")
      try Settled.finished.useNow(folder)
      let name = "Nora Ellis, signed lease"
      @MainActor func send() {
        hand.command("s", .shift)
        #expect(hand.wait(20) { model.copyToSend != nil })
        hand.settle(0.4)
      }
      send()
      let usual = try #require(model.naming?.now.text)
      #expect(hand.press("Name of the copy"))
      hand.settle(0.3)
      hand.type(name)
      hand.press(.enter)
      hand.settle(0.3)
      #expect(hand.press("Sign"))
      #expect(hand.wait { model.sheet == nil && !model.isWalking })
      #expect(desk.pages.contains { $0.marks.contains(where: \.isSignature) })
      send()
      #expect(model.naming?.now.text == name && model.naming?.isTyped == true)
      #expect(hand.press("Save in “Finished”"))
      #expect(hand.wait { model.sheet == nil })
      #expect(files(in: folder) == [name + ".pdf"])
      // It was for that copy.
      send()
      #expect(model.naming?.now.text == usual && model.naming?.isTyped == false)
    }
  }

  /// What happens between two last looks at the same document.
  enum BetweenLooks: CaseIterable { case nothing, escape, otherPages, blackedOut }

  @Test("It counts for the same pages only, not after Escape, and is looked at anew", arguments: BetweenLooks.allCases)
  func nameAfterLeaving(_ what: BetweenLooks) async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      @MainActor func send(only pages: [Page.ID]? = nil) {
        model.send(aim: .send, only: pages)
        #expect(hand.wait(20) { model.copyToSend != nil })
        hand.settle(0.1)
      }
      send()
      model.nameCopy("Lease of Nora Ellis")
      if what == .escape { model.leaveSheet() } else { model.goOn(with: .show(page: 1)) }
      #expect(model.sheet == nil)
      switch what {
      case .nothing, .escape: break
      case .otherPages:
        send(only: [desk.pages[0].id])
        #expect(model.naming?.isTyped == false)
        model.goOn(with: .show(page: 1))
      case .blackedOut:
        desk.take("b")
        desk.scroll(0, 526, to: 400)
        hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
        #expect(desk.marks().first?.blackout?.text?.contains("Nora") == true)
      }
      send()
      let isKept = what == .nothing || what == .blackedOut
      #expect((model.naming?.typed == "Lease of Nora Ellis") == isKept && model.naming?.isTyped == isKept)
      #expect(model.naming?.now.says.isEmpty == (what != .blackedOut), "\(model.naming?.now.says ?? [])")
    }
  }

  @Test("Whoever presses again while the copy is being made waits for that one, and for no other")
  func pressingTwice() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      // Without a moment in between, because this copy is there in no time.
      model.send(aim: .save)
      #expect(model.sheet == .lastLook(.working))
      let first = model.copyBegun
      model.send(aim: .save)
      #expect(model.copyBegun == first && model.sheet == .lastLook(.working))
      // Something else is meant by another button, and for other pages.
      model.send(aim: .send)
      let second = model.copyBegun
      #expect(second != first)
      model.send(aim: .send, only: [desk.pages[0].id])
      #expect(model.copyBegun != second)
      #expect(hand.wait(20) { model.copyToSend != nil } && model.copyToSend?.pages.count == 1)
      // Once it is there, the same button makes it anew, as before.
      let third = model.copyBegun
      model.send(aim: .send, only: [desk.pages[0].id])
      #expect(model.copyBegun != third && hand.wait(20) { model.copyToSend != nil })
      model.leaveSheet()
    }
  }

  @Test("A new name for the pages that are picked goes before the one that was typed in a last look")
  func newNameForThosePicked() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      @MainActor func save(as name: String) {
        model.beginPicking()
        model.pickPages([desk.pages[0].id, desk.pages[1].id])
        model.picking?.name = name
        hand.settle(0.3)
        #expect(hand.press("Save as PDF…") && hand.wait(20) { model.copyToSend != nil })
      }
      for (name, isKept) in [("First", true), ("Third", false)] {
        save(as: "First")
        model.nameCopy("Second")
        model.goOn(with: .show(page: 1))
        hand.settle(0.4)
        save(as: name)
        #expect(model.naming?.now.text == (isKept ? "Second" : "Third"))
        model.leaveSheet()
        hand.settle(0.3)
      }
    }
  }

  /// Where the text with the keyboard is and how much of it can be seen, from the bottom of its window.
  private func typing(in window: NSWindow) -> (all: CGRect, seen: CGRect)? {
    guard let editor = window.firstResponder as? NSTextView else { return nil }
    return (editor.convert(editor.bounds, to: nil), editor.convert(editor.visibleRect, to: nil))
  }

  @Test("In the smallest window the name that says something black is in view before the keyboard goes there")
  func nameInTheSmallestWindow() async throws {
    try await Desk.work(.nothing, size: Measure.smallestWindow) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(Papers.agreement(), named: "Rental agreement Nora Ellis.pdf")))
      let model = hand.model
      try Settled.finished.useNow(desk.files.folder.appending(path: "margin"))
      desk.take("b")
      desk.scroll(0, 526, to: 300)
      hand.waitUntilSharp()
      hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.settle(0.8)
      let field = try #require(self.typing(in: hand.window))
      #expect(field.seen.height >= field.all.height - 0.5, "\(field)")
      if let more = hand.frame(of: Words.current.look.more) {
        #expect(hand.window.frame.height - field.all.minY <= more.minY + 0.5, "\(field) over \(more)")
      }
      hand.type("x")
      #expect(model.naming?.now.text == "x")
    }
  }

  @Test(
    "The keyboard is never in a name that nobody sees, however low the window and large the text", arguments: [1, 1.45])
  func nameWithoutRoom(textScale: CGFloat) async throws {
    try await Desk.onRunLoop {
      let name = LookName(says: ["Nora Ellis"], text: "Lease", proposed: "Lease", stillSays: [])
      let rows = ["Pages", "Signed", "Blacked out", "Size"].map { LookRow($0, "1") }
      var typing: [CGFloat: Bool] = [:]
      for height in stride(from: CGFloat(300), through: 800, by: 25) {
        let size = CGSize(width: 340, height: height)
        let window = NSWindow(
          contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = NSHostingView(
          rootView: LastLook(
            state: .attention(
              rows, message: "“Nora Ellis” can still be read on page 2.", steps: [.blackOut, .leaveOut(page: 2)]),
            name: name, folder: "margin", onSend: { _ in }, onSave: {}, onRetry: {}, onClose: {}
          ).frame(height: height).environment(\.themeOverride, Theme(textScale: textScale)))
        view.sizingOptions = []
        window.contentView = view
        Hand.putOutOfSight(window, size: size)
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let field = self.typing(in: window)
        typing[height] = field != nil
        #expect(window.frame.height == height)
        guard let field else { continue }
        #expect(field.seen.height >= field.all.height - 0.5, "\(field) at \(height)")
        if let more = Hand.frame(of: Words.current.look.more, in: window) {
          #expect(height - field.all.minY <= more.minY + 0.5, "\(field) over \(more) at \(height)")
        }
      }
      #expect(typing[800] == true && typing[300] == false, "\(typing)")
    }
  }

  @Test("Picked pages make room for the last look, which never lies over them", arguments: [900, 1440])
  func besidePickedPages(_ width: CGFloat) async throws {
    let size = CGSize(width: width, height: width == 900 ? 600 : 900)
    try await Desk.work(.agreement, size: size) { desk in
      let (hand, model) = (desk.hand, desk.model)
      try self.begin(desk, isNarrow: width == 900)
      model.pickAll()
      model.sendPicked(.send)
      #expect(hand.wait(40) { model.copyToSend != nil })
      hand.settle(0.6)
      let state = hand.controller.state
      let place = LookPlace(beside: desk.desk.place, isOverPages: true, under: state.deskTop, in: state.size)
      #expect(place.frame.maxX == size.width)
      for number in 1...3 {
        guard let page = hand.frame(of: "Page \(number)") else { continue }
        #expect(page.maxX <= place.frame.minX, "page \(number) \(page) under \(place.frame)")
      }
      let send = try #require(hand.frame(of: "Send anyway…"))
      #expect(place.frame.contains(send))
    }
  }
}
