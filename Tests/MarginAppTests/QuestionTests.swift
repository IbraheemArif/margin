import DeskKit
import Foundation
import MarginCore
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginUI
@testable import PrivateStore

// A file that may or may not be one there is work on.

extension WindowTests {
  @MainActor
  private func question(_ hand: Hand) throws -> MarginMessage {
    hand.settle(0.2)
    return try #require(hand.model.question).message()
  }

  /// Opens a file that was worked on more than once, and goes on with one of those that aren't offered first.
  @MainActor
  private func goOnWithOther(_ sitting: Sitting, _ file: URL) throws {
    Settled.asksAboutWork = true
    sitting.hand.controller.open(file)
    var offers: [WorkOffer] = []
    sitting.hand.wait {
      if case .offering(let all, _) = sitting.state.phase { offers = all }
      return !offers.isEmpty
    }
    #expect(offers.count == 2 && offers.allSatisfy { $0.moment.hasPrefix("Today at ") })
    #expect(Set(offers.map(\.moment)).count == 2, "their dates tell them apart")
    #expect(sitting.hand.controller.model == nil)
    MenuAnchor.onShow = { items in if case .choice(_, _, let choose) = items.last { choose() } }
    defer { MenuAnchor.onShow = nil }
    #expect(sitting.hand.press("Other work…"))
    #expect(sitting.hand.press("Continue"))
    try #require(sitting.hand.wait { sitting.hand.controller.model != nil })
  }

  @Test("The same form for someone else shows nothing of the first one, and asks")
  func sameForm() async throws {
    try await Shelf.work { shelf in
      let olive = try shelf.copy(shelf.files.form, to: "For Olive.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.form)
      let box = first.drawBox()
      #expect(first.quit())

      let second = shelf.sit()
      #expect(second.hand.open(olive))
      let asked = try self.question(second.hand)
      #expect(asked.title == "You worked on a PDF just like this one today.")
      #expect(asked.action == "Continue" && asked.otherAction == "Start fresh")
      #expect(second.hand.boxes().isEmpty && second.model.hasWork == false)
      #expect(second.bar.isEmpty, "nothing is kept yet")
      #expect(try second.documents.count == 1)

      #expect(second.hand.press("Start fresh"))
      #expect(second.model.question == nil && second.hand.boxes().isEmpty)
      let own = second.drawBox(300)
      second.waitUntilKept()
      #expect(second.quit())

      // Both are there, each on its own file, and neither is asked about again.
      let third = shelf.sit()
      third.hand.open(olive)
      #expect(third.model.question == nil && third.hand.boxes() == [own])
      let other = third.window()
      other.open(shelf.files.form)
      #expect(other.model.question == nil && other.boxes() == [box])
    }
  }

  /// The form for Nora is done. Its file is copied for Olive, who lives at the same address.
  @Test("A copy can carry on with the work on the first one, which stays as it was")
  func carryOn() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "For Olive.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let noras = first.drawBox()
      first.model.holdBack([first.model.packet.pages[2].id])
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.hand.settle(0.4)
      #expect(second.hand.boxes().isEmpty)
      second.hand.press(.enter)
      #expect(second.hand.wait { second.hand.boxes() == [noras] }, "with the keyboard alone")
      #expect(second.model.packet.pages.count == 2 && !second.model.packet.canUndo)
      #expect(second.model.message == nil, "nothing was done in between")
      second.hand.waitUntilSharp()
      second.model.change { $0.delete(marks: [noras]) }
      let olives = second.drawBox(300)
      #expect(second.waitUntilKept())
      #expect(try second.documents.map(\.name) == ["For Olive.pdf", "Rental agreement.pdf"])
      #expect(second.quit())

      // Each file has its own, and nobody is asked again.
      let third = shelf.sit()
      third.hand.open(shelf.files.agreement)
      #expect(third.model.question == nil && third.hand.boxes() == [noras])
      let other = third.window()
      other.open(copy)
      #expect(other.model.question == nil && other.boxes() == [olives])
    }
  }

  /// Nothing tells a file that a service wrote again from a new one for someone else, so it is copied as well. It isn't
  /// shown twice, or on a memory stick there would be one more with each time it is opened.
  @Test("A file that is written again and again has one work that is offered")
  func writtenAgain() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      var marks: [Mark.ID] = []
      for round in 0..<3 {
        let sitting = shelf.sit()
        #expect(sitting.state.recents.count == min(round, 1))
        sitting.hand.open(file)
        if round > 0 {
          #expect(try self.question(sitting.hand).choices.isEmpty, "there is only one to carry on with")
          #expect(sitting.hand.press("Continue"))
          #expect(sitting.hand.wait { sitting.hand.boxes() == marks })
        }
        marks.append(sitting.drawBox(100 + CGFloat(round) * 90))
        sitting.waitUntilKept()
        #expect(sitting.quit())
        try shelf.writeAnew(file)
      }
    }
  }

  @Test("What is done before the question is answered is never lost")
  func beforeAnswering() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      let own = second.drawBox(300)
      #expect(second.waitUntilKept(), "it is kept without an answer")
      #expect(second.model.question != nil && second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "This is your earlier work.")
      second.waitUntilKept()
      #expect(second.quit())

      // Now there are two works on this one file, and their dates tell them apart.
      let third = shelf.sit()
      try self.goOnWithOther(third, copy)
      #expect(third.hand.boxes() == [own] && third.model.question == nil, "the older one")
    }
  }

  @Test("Closing the question leaves everything as it is, and it is asked again")
  func putAside() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let before = try Data(contentsOf: shelf.place.folder.appending(path: "index"))
      let second = shelf.sit()
      second.hand.open(copy)
      #expect(second.hand.press("Close"))
      #expect(second.model.question == nil)
      second.hand.settle(1)
      #expect(second.quit())
      #expect(try Data(contentsOf: shelf.place.folder.appending(path: "index")) == before)
      let third = shelf.sit()
      third.hand.open(copy)
      #expect(third.model.question != nil)
    }
  }

  @Test("A PDF that has changed keeps its marks if someone asks for them")
  func changed() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      first.model.insert([shelf.files.form], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      let pages = first.model.packet.pages.map(\.id)
      first.model.holdBack([pages[1]])
      #expect(first.quit())

      // Written again by another app, with two more pages.
      try Papers.report(5).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      let asked = try self.question(second.hand)
      #expect(asked.title == "This PDF has changed since you worked on it.")
      #expect(asked.action == "Continue" && asked.otherAction == "Start fresh")
      #expect(second.hand.boxes().isEmpty && second.model.packet.pages.count == 5)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "Your earlier work is on this PDF now.")
      let packet = second.model.packet
      #expect(packet.pages.count == 5 && packet.heldBack.map(\.id) == [pages[1]])
      #expect(packet.pages.contains { $0.source?.file.pageCount == 1 }, "the added form too")
      #expect(second.waitUntilKept())
      #expect(try second.documents.count == 2, "the earlier work is as it was")
      second.hand.settle(0.3)
      #expect(second.quit())

      let third = shelf.sit()
      #expect(third.state.recents.map(\.name) == ["Report"], "but nobody needs it twice")
      third.hand.open(file)
      #expect(third.model.question == nil && third.hand.boxes() == [box])
    }
  }

  @Test("Marks that were made two versions ago are the ones that are brought, and not those of a version in between")
  func marksTwoVersionsAgo() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      #expect(first.quit())
      // This one was only looked at.
      try Papers.report(4).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Start fresh"))
      second.hand.settle(1.5)
      #expect(second.quit())

      try Papers.report(5).write(to: file)
      let third = shelf.sit()
      third.hand.open(file)
      #expect(try self.question(third.hand).title == "This PDF has changed since you worked on it.")
      #expect(third.hand.press("Continue"))
      #expect(third.hand.wait { third.model.message != nil })
      #expect(third.hand.boxes() == [box] && third.model.message?.title == "Your earlier work is on this PDF now.")
    }
  }

  @Test("Someone who only read a PDF isn't asked about their work on it")
  func neverWorkedOn() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let form = first.window()
      form.open(shelf.files.form)
      form.settle(1.5)
      #expect(first.quit())
      let copy = try shelf.copy(shelf.files.form, to: "For Olive.pdf")
      try Papers.report(4).write(to: file)

      let second = shelf.sit()
      #expect(second.state.recents.count == 2, "it is remembered that they were opened")
      second.hand.open(file)
      #expect(second.model.question == nil)
      let other = second.window()
      other.open(copy)
      #expect(other.model.question == nil)
      // Nor if they choose it from the list, where its name is the old one's.
      second.hand.settle(1)
      let draft = try #require(second.windows.recents.documents.last { $0.title == "Draft" })
      second.windows.open(draft)
      second.hand.settle(0.5)
      #expect(second.windows.all.allSatisfy { $0.model?.question == nil } && second.said.isEmpty)
    }
  }

  enum Asked: CaseIterable, Sendable { case writtenAgain, changed }

  /// Someone sees the form empty, goes on without answering, and opens it again the next day.
  @Test("A question that nobody answered is asked again, beside what was done since", arguments: Asked.allCases)
  func unanswered(_ what: Asked) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let earlier = first.drawBox()
      #expect(first.quit())
      if what == .changed { try Papers.report(4).write(to: file) } else { try shelf.writeAnew(file) }

      let second = shelf.sit()
      second.hand.open(file)
      let title = try self.question(second.hand).title
      let own = second.drawBox(300)
      #expect(second.hand.press("Close"), "that isn't an answer")
      second.waitUntilKept()
      #expect(second.quit())

      let third = shelf.sit()
      third.hand.open(file)
      #expect(third.hand.boxes() == [own], "it is this file's own")
      #expect(try self.question(third.hand).title == title)
      #expect(third.hand.press("Continue"))
      #expect(third.hand.wait { third.hand.boxes() == [earlier] })
      third.waitUntilKept()
      #expect(third.quit())

      // It was answered. What there is now are two works on one file.
      let fourth = shelf.sit()
      try self.goOnWithOther(fourth, file)
      #expect(fourth.hand.boxes() == [own] && fourth.model.question == nil)
    }
  }

  @Test("Start fresh is an answer, and nobody is asked again")
  func startFresh() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.drawBox()
      #expect(first.quit())
      try Papers.report(4).write(to: file)
      for isFirst in [true, false] {
        let sitting = shelf.sit()
        sitting.hand.open(file)
        #expect((sitting.model.question != nil) == isFirst)
        if isFirst { #expect(sitting.hand.press("Start fresh")) }
        #expect(sitting.quit())
      }
    }
  }

  // MARK: Pages of another version

  @MainActor
  private func title(_ page: Page) -> String {
    let text = page.source.flatMap { file, index in file.withPage(index) { $0.string } } ?? nil
    return String((text ?? "").prefix { !$0.isNewline })
  }

  /// Puts a page in front of a PDF, as someone does who sends a new version with a cover.
  private func putCover(of other: URL, on file: URL) throws {
    let new = try #require(PDFDocument(url: file))
    let cover = try #require(PDFDocument(url: other)?.page(at: 0))
    new.insert(cover, at: 0)
    #expect(new.write(to: file))
  }

  @Test("After a page was put in front, the same page is held back, and the same one has the black on it")
  func pagesMove() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let pages = first.model.packet.pages
      #expect(self.title(pages[1]) == "Part 2")
      first.model.holdBack([pages[1].id])
      first.model.add(.blackout(CGRect(x: 60, y: 100, width: 90, height: 20)), to: pages[2].id)
      #expect(first.quit())
      try self.putCover(of: shelf.files.statement, on: file)

      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.model.message != nil })
      let sent = second.model.packet.pages
      #expect(sent.count == 3 && sent.map(self.title).suffix(2) == ["Part 1", "Part 3"])
      #expect(sent[2].hasBlackout && second.model.heldPageCount == 1)
      #expect(
        second.model.message?.detail
          == "The PDF has changed. Check 2 places before you send it, above all what’s blacked out or left out."
      )
    }
  }

  @Test("Pages that are gone are called left out or blacked out, whichever they were")
  func pagesThatAreGone() {
    func said(_ held: Int, _ black: Int) -> String? {
      Words.current.keeping.questions.brought(Words.Check(lostHeld: held, lostBlack: black)).detail
    }
    #expect(said(0, 0) == "The PDF has changed.")
    #expect(
      said(2, 0)
        == "The PDF has changed. 2 pages you left out are gone. What was on them may be on other pages now.")
    #expect(
      said(1, 1)
        == "The PDF has changed. 1 page you left out and 1 page with something blacked out are gone. "
        + "What was on them may be on other pages now.")
  }

  /// Every page is another one by its words, so nothing is known again.
  @Test("A page that is held back and isn't known again is said by its number")
  func doubtfulPages() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let pages = first.model.packet.pages
      first.model.holdBack([pages[1].id])
      first.model.add(.blackout(CGRect(x: 60, y: 100, width: 90, height: 20)), to: pages[2].id)
      #expect(first.quit())
      // The first page is as it was, and the others are those of something else.
      let new = try #require(PDFDocument(url: file))
      let other = try #require(PDFDocument(url: shelf.files.agreement))
      for number in [2, 1] {
        new.removePage(at: number)
        new.insert(try #require(other.page(at: number)), at: number)
      }
      #expect(new.write(to: file))

      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.model.message != nil })
      let said = try #require(second.model.message?.detail)
      #expect(said.contains("above all what’s blacked out on page 2."), "\(said)")
      #expect(said.hasSuffix("Page 2 is left out, and may not be the one you meant."), "\(said)")
    }
  }

  /// A scanner or a browser uses the same name again and again.
  @Test("Another document in the place of one that was worked on isn't called the same, and Return begins anew")
  func anotherInItsPlace() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.copy(shelf.files.agreement, to: "Scan.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      #expect(first.quit())
      let filed = shelf.files.folder.appending(path: "Lease.pdf")
      try FileManager.default.moveItem(at: file, to: filed)
      try Papers.report(3).write(to: file)

      let second = shelf.sit()
      second.hand.open(file)
      let asked = try self.question(second.hand)
      #expect(asked.title == "This isn’t the PDF you worked on here.")
      #expect(asked.action == "Start fresh" && asked.otherAction == "Continue")
      second.hand.settle(0.4)
      second.hand.press(.enter)
      #expect(second.model.question == nil && second.hand.boxes().isEmpty)
      #expect(second.quit())

      // Another one again, and this time the marks are brought by mistake. The lease is still offered.
      try Papers.agreement().write(to: shelf.files.folder.appending(path: "x"))
      try FileManager.default.removeItem(at: file)
      try FileManager.default.copyItem(at: shelf.files.invoice, to: file)
      let third = shelf.sit()
      third.hand.open(file)
      #expect(third.hand.press("Continue"))
      #expect(third.hand.wait { !third.hand.boxes().isEmpty })
      third.waitUntilKept()
      #expect(third.quit())
      let fourth = shelf.sit()
      #expect(fourth.windows.recents.documents.count == 3)
      fourth.hand.open(filed)
      #expect(fourth.hand.boxes() == [box] && fourth.model.question == nil)
    }
  }

  // MARK: Stopped in the middle

  enum Paper: CaseIterable, Sendable { case pdf, photo }

  /// A page with nothing on it, as a camera sees it.
  private func photo(_ grey: CGFloat) throws -> Data {
    let context = try #require(
      CGContext(
        data: nil, width: 600, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
    let image = try #require(context.makeImage())
    return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
  }

  @Test(
    "Stopped in the middle of bringing the marks, the app asks again as if nobody had pressed it",
    arguments: Paper.allCases)
  func stoppedWhileBringing(_ paper: Paper) async throws {
    try await Shelf.work { shelf in
      let old = try paper == .pdf ? Papers.report(3) : self.photo(0.4)
      let file = try shelf.files.add(old, named: paper == .pdf ? "Report.pdf" : "Scan.png")
      let first = shelf.sit()
      first.hand.open(file)
      let page = first.model.packet.pages.count - 1
      first.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20)), to: first.model.packet.pages[page].id)
      #expect(first.quit())
      try (paper == .pdf ? Papers.report(2) : self.photo(0.8)).write(to: file)
      // The work was copied for the new version, and then the app was gone.
      try shelf.inStore { store in
        let document = try #require(try await store.documents().first)
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        try await store.begin(opened, copying: document.id, as: WorkState.self).close()
      }
      let new = try ReadFile(file).digest
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.packet.savedWork.sources.map(\.digest) == (paper == .pdf ? [new] : []))
      #expect(second.model.heldDetailCount == 0 && second.model.question != nil)
      if paper == .photo { #expect(second.model.packet.pictures.map(\.digest) == [new]) }
      second.model.endQuestion(paper == .pdf ? .action : .otherAction)
      #expect(second.hand.wait { second.model.message != nil })
      #expect(second.model.heldDetailCount == (paper == .pdf ? 0 : 1))
    }
  }

  enum Version: CaseIterable, Sendable { case shorter, asLong }

  /// The first version of the app wrote the copy down before it was fitted, and could be stopped just then.
  @Test("Marks that the app brought halfway before are mentioned like any others", arguments: Version.allCases)
  func broughtHalfway(_ version: Version) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "5550104728"),
        to: first.model.packet.pages[2].id)
      #expect(first.quit())
      try (version == .shorter ? Papers.report(2) : Papers.agreement()).write(to: file)
      try shelf.inStore { store in
        let document = try #require(try await store.documents().first)
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        let work = try await store.begin(opened, copying: document.id, as: WorkState.self)
        work.update(try #require(work.restored))
        try await work.close()
      }
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.heldDetailCount == (version == .shorter ? 0 : 1))
      let said = try #require(second.model.message)
      #expect(
        said.title
          == (version == .shorter
            ? "None of your earlier work fits this PDF." : "Your earlier work is on this PDF now."))
      #expect(version == .shorter || said.detail?.contains("above all what’s blacked out") == true)
      if version == .asLong {
        second.hand.settle(0.4)
        #expect(second.hand.press("Show the first"))
        #expect(second.hand.wait { second.model.currentPage == second.model.packet.pages[2].id })
      }
    }
  }

  @Test("What is done while earlier work is being opened isn’t lost either")
  func meanwhile() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.model.endQuestion(.action)
      var own: [Mark.ID] = []
      let wasDone = second.hand.wait {
        if second.hand.boxes().contains(box) { return true }
        own.append(second.drawBox(200 + CGFloat(own.count)))
        return false
      }
      #expect(wasDone && second.hand.boxes() == [box])
      second.waitUntilKept()
      #expect(second.quit())
      let third = shelf.sit()
      third.hand.open(copy)
      guard !own.isEmpty else { return }
      third.model.endQuestion(.choice(1))
      #expect(third.hand.wait { third.hand.boxes() == own })
    }
  }

  @Test("What had no place in a changed PDF is said, and its earlier work still offered")
  func changedTooMuch() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      first.model.add(
        .box(CGRect(x: 90, y: 90, width: 50, height: 50)), to: first.model.packet.pages[2].id)
      #expect(first.quit())
      try Papers.report(2).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.message?.title == "Some of your earlier work is on this PDF now.")
      #expect(second.model.packet.pages.count == 2)
      second.waitUntilKept()
      #expect(second.hand.wait { second.state.recents.count == 2 })
    }
  }

  @Test("What was done just before the marks were brought is mentioned, and kept")
  func ownMarks() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      let earlier = first.drawBox()
      #expect(first.quit())
      try Papers.report(4).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      let own = second.drawBox(300)
      second.waitUntilKept()
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.model.message != nil })
      #expect(
        second.hand.boxes() == [earlier] && second.model.message?.title == "Your earlier work is on this PDF now.")
      #expect(second.model.message?.detail?.contains("What you did just now is saved too") == true)
      second.waitUntilKept()
      #expect(second.quit())
      #expect(try shelf.isKept(own))
      #expect(try shelf.isKept(earlier))
    }
  }

  @Test("Two windows can't go on with the same work on one file")
  func carryOnTwice() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.drawBox(300)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.quit())

      let third = shelf.sit()
      let other = third.window()
      Settled.asksAboutWork = true
      @MainActor func isOffered(in hand: Hand) -> Bool {
        if case .offering(let offers, _) = hand.controller.state.phase { offers.count == 2 } else { false }
      }
      for hand in [third.hand, other] {
        hand.controller.open(copy)
        #expect(hand.wait { isOffered(in: hand) })
      }
      #expect(third.hand.press("Continue"))
      #expect(third.hand.wait { third.hand.controller.model != nil && third.hand.boxes() == [box] })
      #expect(other.press("Continue"))
      #expect(other.wait { other.controller.state.phase == .empty }, "the other window came forward")
      #expect(other.controller.model == nil)
      #expect(third.hand.boxes() == [box] && !third.said.contains { $0.kind == .problem })
    }
  }

  // MARK: Chosen by name

  /// Nora's form was filed away under her name. The same blank form lies in the old place, for Olive.
  @Test("A recent document doesn't show its work on another file with the same contents before it has asked")
  func chosenAfterFilingAway() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.form
      let blank = try Data(contentsOf: file)
      let first = shelf.sit()
      first.hand.open(file)
      let noras = first.drawBox()
      #expect(first.quit())
      try FileManager.default.moveItem(at: file, to: shelf.files.folder.appending(path: "Nora.pdf"))
      try blank.write(to: file)
      let second = shelf.sit()
      let document = try #require(second.windows.recents.documents.first)
      second.windows.open(document)
      #expect(second.hand.wait { second.hand.controller.model != nil })
      #expect(second.hand.boxes().isEmpty)
      #expect(try self.question(second.hand).title == "You worked on a PDF just like this one today.")
      #expect(second.hand.press("Start fresh"))
      let olives = second.drawBox(300)
      second.waitUntilKept()
      #expect(second.quit())
      #expect(try shelf.isKept(noras))
      #expect(try shelf.isKept(olives))
    }
  }

  /// Its own file is gone, and someone shows an identical one that has work of its own.
  @Test("Shown the file of a recent document, the app opens it without a question if it is the same")
  func shownAnIdenticalFile() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(copy)
      let wanted = first.drawBox()
      first.waitUntilKept()
      let document = try #require(try first.documents.first)
      let other = first.window()
      other.open(shelf.files.agreement)
      #expect(other.press("Start fresh"))
      first.drawBox(300, on: other)
      other.settle(1.5)
      #expect(first.quit())
      try FileManager.default.removeItem(at: copy)
      let second = shelf.sit()
      second.hand.controller.open(document, at: shelf.files.agreement)
      #expect(second.hand.wait { second.hand.controller.model != nil })
      #expect(second.hand.boxes() == [wanted] && second.model.question == nil)
    }
  }
}

/// What the question says, without a window.
struct WorkQuestionTests {
  private static let now = Date()

  private func work(_ names: [(name: String, ago: TimeInterval)]) throws -> [EarlierWork] {
    let files = try SampleFiles()
    defer { files.delete() }
    return try names.enumerated().map { number, item in
      let file = files.folder.appending(path: "\(number)", directoryHint: .isDirectory).appending(path: item.name)
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: files.form, to: file)
      let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
      var glance = WorkGlance()
      (glance.hasWork, glance.changedAt) = (true, Self.now.addingTimeInterval(-item.ago))
      return EarlierWork(
        document: Document(id: DocumentID(), of: opened, savedAt: Self.now, revision: UInt64(number)),
        glance: glance)
    }
  }

  @Test("Choices are told apart by the names of the files, or else by their times")
  func choices() throws {
    func choices(_ names: [(name: String, ago: TimeInterval)]) throws -> [String] {
      WorkQuestion.sameContents(try work(names)).message(now: Self.now).choices
    }
    let named = try choices([("For Nora.pdf", 0), ("For Olive.pdf", 0)])
    #expect(named.map { $0.prefix { $0 != "," } } == ["For Nora", "For Olive"])
    let start = Calendar.current.dateInterval(of: .minute, for: Self.now)?.start ?? Self.now
    let sinceMinute = Self.now.timeIntervalSince(start)
    let same = try choices([("Form.pdf", sinceMinute - 1), ("Form.pdf", sinceMinute - 40)])
    #expect(Set(same).count == 2 && same.allSatisfy { !$0.contains("Form") }, "\(same)")
    let days = try choices([("Form.pdf", 0), ("Form.pdf", 3 * 86_400)])
    #expect(days.allSatisfy { $0.count { $0 == ":" } == 1 }, "\(days)")
  }

  /// The clock was wrong for a while, so what was done then seems to come from the future.
  @Test("Work is dated by when something was done to it, also if that is still to come")
  func dates() throws {
    let day = 86_400.0
    for (ago, text) in [(0, "today"), (day, "yesterday"), (-40 * day, nil), (30 * day, nil)] as [(Double, String?)] {
      let title = WorkQuestion.several(try work([("Form.pdf", ago)])).message(now: Self.now).title
      if let text {
        #expect(title == "You worked on this PDF \(text).")
      } else {
        #expect(!title.contains("today") && title.contains(" on "), "\(title)")
      }
    }
  }
}
