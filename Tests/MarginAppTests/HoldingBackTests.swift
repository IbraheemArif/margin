import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  // MARK: Blacking out

  @Test("The black goes over whole words, and what is shown while dragging is what goes")
  func wholeWords() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.scroll(0, 675, to: 500)
      let place = desk.hand.onPage(0, 160, 675)
      desk.hand.mouse(.leftMouseDown, place)
      // Into the middle of the date, so that its first words are covered and *1994* isn't.
      for x in stride(from: 170.0, through: 268, by: 14) {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, x, 676))
      }
      let preview = try #require((desk.desk.gesture as? CoverGesture)?.covers)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 268, 676))
      desk.hand.settle()
      let made = desk.marks().compactMap(\.blackout)
      #expect(made.count == 1 && preview.count == 1)
      #expect(zip(made, preview).allSatisfy { $0.area.isNear($1.area, within: 0.001) })
      // They stand apart, as in two cells.
      #expect(made.map(\.text) == ["5550104728\tBorn 9"])
      #expect(desk.model.packet.undoName == "Black Out")
    }
  }

  @Test("Over several lines each gets its own bar, and all of them are one step")
  func severalLines() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 182, 526), to: desk.hand.onPage(0, 100, 553))
      let made = desk.marks().compactMap(\.blackout)
      #expect(made.count == 3)
      #expect(made[1].text?.hasPrefix("there and look") == true)
      desk.hand.command("z")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("No part of a letter looks out from under the black")
  func tails() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      // *Passport* has a tail, and its letters are said to be lower than they are.
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      desk.hand.press(.escape)
      desk.hand.scroll(300)
      desk.hand.waitUntilSharp()
      let area = try #require(desk.marks().first).frame
      let image = try Snapshot().picture(of: desk.hand.window, scale: 2)
      // Along the edges of the black every pixel is like the next. A letter would stand out, even
      // one that is seen by only a part of a pixel.
      for (edge, rows) in [(792 - area.minY, -1...1), (792 - area.maxY, -2...0)] {
        let start = desk.hand.onPage(0, area.minX + 2, edge)
        for row in rows {
          let line = image.pixels(
            in: CGRect(
              x: start.x * 2, y: (start.y * 2).rounded(.down) + CGFloat(row), width: 280, height: 1)
          )
          let green = stride(from: 1, to: line.count, by: 4).map { Int(line[$0]) }
          #expect((green.max() ?? 0) - (green.min() ?? 255) <= 6)
        }
      }
    }
  }

  @Test("Over a picture, or with Option, it is a free area")
  func freeArea() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 70, 120), to: desk.hand.onPage(0, 140, 200))
      #expect(desk.marks().count == 1)
      #expect(desk.marks()[0].frame.isNear(CGRect(x: 70, y: 592, width: 70, height: 80)))
      #expect(desk.marks()[0].blackout?.text == "", "somebody has looked, and there is nothing")
      // Away from the foot of the window, where the paper would scroll under what is drawn.
      desk.scroll(0, 660, to: 500)
      desk.hand.drag(
        from: desk.hand.onPage(0, 60, 660), to: desk.hand.onPage(0, 300, 690), flags: .option)
      #expect(desk.marks()[1].frame.isNear(CGRect(x: 60, y: 102, width: 240, height: 30)))
      #expect(desk.marks()[1].blackout?.text?.contains("5550104728") == true)
    }
  }

  @Test("While the last look is open the offer to cover the same elsewhere waits, and is there again afterwards")
  func offerWaitsForTheLastLook() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("b")
      hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
      #expect(hand.wait { model.message?.title == "“Nora Ellis” is on page 2 too." })
      hand.settle(0.4)
      let offer = try #require(hand.frames(of: "Black out there too").first)
      hand.command("s", .shift)
      #expect(hand.wait(40) { model.copyToSend != nil })
      hand.settle(0.4)
      #expect(model.message == nil)
      // The last look offers the same itself, and that is the only button for it.
      let state = hand.controller.state
      let look = LookPlace(beside: desk.desk.place, under: state.deskTop, in: state.size).frame
      let buttons = hand.frames(of: "Black out there too")
      #expect(buttons.count == 1 && buttons.allSatisfy { look.contains($0) }, "\(buttons) in \(look)")
      #expect(!look.intersects(offer), "the offer stands elsewhere")
      // Whoever goes back finds it as it was, and it can be pressed.
      hand.press(.escape)
      hand.settle(0.4)
      #expect(model.sheet == nil && model.message?.title == "“Nora Ellis” is on page 2 too.")
      #expect(hand.frames(of: "Black out there too") == [offer])
      #expect(hand.press("Black out there too") && desk.marks(1).count(where: \.isBlackout) == 1)
      hand.command("s", .shift)
      #expect(hand.wait(40) { model.copyToSend != nil })
      hand.settle(0.4)
      #expect(hand.frames(of: "Black out there too").isEmpty)
      hand.press(.escape)
      #expect(model.message == nil, "there is nothing left to cover")
    }
  }

  @Test("What is written elsewhere too is offered, and covered in one step")
  func elsewhere() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      // Her name is on page 1, and under the line on page 2.
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.marks().compactMap { $0.blackout?.text } == ["Nora Ellis,"])
      #expect(desk.hand.wait { desk.model.message != nil })
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 2 too.")
      desk.model.messages.endShown(.action)
      #expect(desk.marks(1).compactMap { $0.blackout?.text } == ["Nora Ellis"])
      desk.hand.command("z")
      #expect(desk.marks(1).isEmpty && desk.marks().count == 1)
    }
  }

  @Test("The note in the margin puts it back")
  func uncovering() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      desk.hand.scroll(300)
      desk.hand.settle(0.6)
      let note = try #require(desk.desk.margin.notes.first { $0.kind == .heldDetail })
      #expect(note.title == "Passport" && note.detail == "Passport 5550104728")
      desk.hand.click(CGPoint(x: 1222, y: desk.hand.onPage(0, 0, 675).y))
      #expect(desk.marks().isEmpty)
      #expect(desk.model.packet.undoName == "Put Back")
    }
  }

  // MARK: Pages

  @Test(
    "A page that is held back flies to where it stays, and back when it is undone halfway", arguments: Movement.allCases
  )
  func flights(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      let hand = desk.hand
      desk.model.holdBack([desk.pages[2].id])
      #expect(hand.wait { hand.frame(of: "My notes") != nil }, "it is called by its first line")
      desk.model.putBack(desk.model.heldPages[0].id)
      #expect(hand.wait { hand.frame(of: "Page 3") != nil && hand.frame(of: "My notes") == nil })

      desk.model.holdBack([desk.pages[2].id])
      hand.settle(0.1)
      #expect((hand.frame(of: "My notes") == nil) == (movement == .moves), "it isn't there yet")
      hand.command("z")
      #expect((hand.frame(of: "Page 3") == nil) == (movement == .moves), "nor is it back")
      #expect(hand.wait(3) { hand.frame(of: "Page 3") != nil } && desk.pages.count == 3)
      #expect(hand.frame(of: "My notes") == nil)
    }
  }

  @Test("A page that is held back has no note in the margin, whose head counts it once nothing is left to do")
  func heldPage() async throws {
    try await Desk.work(.agreement) { desk in
      let third = desk.pages[2].id
      desk.model.holdBack([third])
      #expect(desk.hand.wait { desk.model.title(ofHeld: third) == "My notes" })
      desk.hand.settle(0.6)
      #expect(!desk.desk.margin.notes.contains { $0.id == third.uuidString })
      // The reason for what is to be done next comes first.
      #expect(desk.model.head.detail == "Your signature is missing.")
      desk.model.ignore(BlankPlace(page: desk.pages[1].id, blank: "tenant"))
      #expect(desk.model.head.detail == "A page is left out.")
      desk.model.putBack(third)
      #expect(desk.pages.count == 3)
    }
  }

  @Test("The only page can't be taken out, and the window says why")
  func onlyPage() async throws {
    try await Desk.work(.form) { desk in
      desk.model.holdBack([desk.pages[0].id])
      #expect(desk.pages.count == 1)
      #expect(desk.model.message?.kind == .problem)
      #expect(desk.hand.choose("Leave Out Page") == false, "the menu doesn't offer it")
    }
  }

  @Test("Pages are carried to another place in the strip, and the desk follows")
  func reordering() async throws {
    try await Desk.work(.agreement) { desk in
      let before = desk.pages.map(\.id)
      // The first small page, to under the second one.
      desk.hand.drag(
        (0...24).map { Desk.small(0) + CGPoint(x: 0, y: CGFloat($0) * 4.5) }, wait: 0.02)
      desk.hand.settle(0.8)
      #expect(desk.pages.map(\.id) == [before[1], before[0], before[2]])
      #expect(desk.desk.currentLayout.sheets.map(\.id) == desk.pages.map(\.id))
      desk.hand.command("z")
      #expect(desk.pages.map(\.id) == before)
    }
  }

  @Test("Turning pages from the menu turns what is on them")
  func turning() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(.box(CGRect(x: 100, y: 700, width: 50, height: 20)), to: desk.pages[0].id)
      #expect(desk.hand.choose("Turn Page Right"))
      #expect(desk.pages[0].size == CGSize(width: 792, height: 612))
      #expect(desk.marks()[0].frame.isNear(CGRect(x: 700, y: 462, width: 20, height: 50)))
      desk.hand.waitUntilSharp()
      #expect(desk.hand.choose("Turn Page Left"))
      #expect(desk.marks()[0].frame.isNear(CGRect(x: 100, y: 700, width: 50, height: 20)))
    }
  }

  @Test("PDFs and photos can be put between the pages")
  func inserting() async throws {
    try await Desk.work(.agreement) { desk in
      let photo = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      desk.model.insert([desk.files.form, photo], at: 1)
      #expect(desk.hand.wait { desk.pages.count == 5 })
      #expect(desk.pages[1].source?.file.url == desk.files.form)
      #expect(desk.pages[2].picture != nil)
      // The photo is one of the originals now, and no copy goes over it.
      #expect(throws: Problem.wouldReplaceSource) {
        try desk.model.packet.save(Data([1]), to: photo)
      }
      let locked = try desk.files.add(
        Papers.locked(Papers.form(), password: "x"), named: "Locked.pdf")
      desk.model.insert([locked], at: 0)
      #expect(desk.hand.wait { desk.model.message?.kind == .problem })
      #expect(desk.pages.count == 5)
    }
  }

  @Test("A page carried out of the window is a clean PDF with one page")
  func carryingOut() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let packet = Packet(try SourceFile(opening: files.agreement))
    let place = files.folder.appending(path: "Page.pdf")
    func order(_ index: Int, named name: String = "Page") -> PagePromise.Order {
      PagePromise.Order(
        page: packet.pages[index], number: index + 1, packet: packet, name: .plain(name),
        reader: PDFKitReader())
    }
    guard case .written = await PagePromise.write(order(1), to: place) else { return #expect(Bool(false), "no file") }
    let copy = try #require(PDFDocument(url: place))
    #expect(copy.pageCount == 1 && copy.string?.contains("What we agreed") == true)
    #expect(copy.documentAttributes?[PDFDocumentAttribute.titleAttribute] == nil)
    // Finder finds a free name. Should there be a file after all, it stays as it is.
    if case .failed = await PagePromise.write(order(0), to: place) {} else { Issue.record("it was written over") }
    #expect(PDFDocument(url: place)?.string == copy.string)
    let promise = PagePromise.provider(for: order(0, named: "a/b: c")) { _ in }
    let name = promise.delegate?.filePromiseProvider(promise, fileNameForType: "com.adobe.pdf")
    #expect(name == "a b  c.pdf")
  }

  @Test("What stops a page that is carried out is said with the number that is written under it")
  func carryingOutFails() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    var packet = Packet(try SourceFile(opening: files.agreement))
    // Black, but not where the name is.
    let area = CGRect(x: 60, y: 60, width: 80, height: 20)
    try packet.add(.blackout(area, text: "Nora Ellis"), to: packet.pages[1].id)
    let place = files.folder.appending(path: "Page.pdf")
    let order = PagePromise.Order(
      page: packet.pages[1], number: 2, packet: packet, name: .plain("Page"), reader: PDFKitReader())
    guard case .failed(let said) = await PagePromise.write(order, to: place) else {
      return #expect(Bool(false), "it was let through")
    }
    #expect(said.localizedDescription.hasPrefix("A name you blacked out on page 2 can still be read on the same page."))
    #expect(!FileManager.default.fileExists(atPath: place.path))
  }

  // MARK: Signing

  @Test("The first time, a click on the line asks for the name, and then signs the line")
  func signing() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[1].id
      desk.desk.reveal(page, nil, isGentle: false)
      desk.hand.waitUntilSharp()
      desk.take("s")
      desk.hand.click(desk.hand.onPage(1, 420, 618))
      #expect(desk.model.sheet == .signature(.blank(BlankPlace(page: page, blank: "tenant"))))
      desk.hand.settle(0.5)
      Job().writeName(desk.hand)
      #expect(desk.model.sheet == nil && desk.model.signatureCount == 1)
      let mark = try #require(desk.marks(1).first)
      guard case .signature(let placed) = mark.kind else { return }
      // The line on the pad lies on the line of the page.
      let foot =
        placed.frame.minY + placed.signature.baseline * placed.frame.width
        / placed.signature.size.width
      #expect(abs(foot - (792 - 632)) < 0.5)
      #expect(placed.frame.minX > 320 && placed.frame.maxX < 557)
      #expect(desk.model.waitingCount == 0)
      // After that a click is enough, also where there is no line.
      desk.hand.press(.escape)
      desk.take("s")
      desk.hand.click(desk.hand.onPage(1, 100, 700))
      #expect(desk.marks(1).count == 2)
    }
  }
}
