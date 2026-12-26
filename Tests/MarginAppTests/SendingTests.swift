import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  @Test("Whole jobs, from opening to the saved bytes and back with undo")
  func jobs() async throws {
    try await Desk.onRunLoop {
      let job = Job()
      try job.fillForm()
      try job.signAgreement()
      #expect(job.problems == [])
    }
  }

  @Test("The last look says what is left undone, and it can still be sent")
  func attention() async throws {
    try await Desk.work(.form) { desk in
      desk.model.send()
      #expect(desk.model.sheet == .lastLook(.working) && desk.model.copyToSend == nil)
      #expect(desk.hand.wait(20) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(let rows, let message, let steps)) = desk.model.sheet else {
        return #expect(Bool(false), "it says nothing")
      }
      #expect(message == "Seven blanks are still empty." && steps == [.fillIn(count: 7)], "\(message)")
      #expect(rows.first { $0.label == "Blanks left" }?.needsLook == true)
      #expect(desk.model.copyToSend != nil)
      #expect(desk.model.naming?.now.text == "New patient" && desk.hand.frame(of: "Fill them in") != nil)
      // Whoever wants a file after all can have it from here.
      var panels: [NSSavePanel] = []
      desk.hand.controller.onPanel = { panels.append($0) }
      Settled.finished.place = .eachTime
      #expect(desk.hand.press("Save anyway…") && panels.count == 1)
      #expect(panels.first?.nameFieldStringValue == "New patient copy.pdf")
      desk.hand.press(.escape)
      #expect(desk.model.sheet == nil && desk.model.copyToSend == nil)
    }
  }

  @Test("However much the last look has to say, its buttons can be reached in the smallest window")
  func longSlip() async throws {
    try await Desk.work(.statement, size: Measure.smallestWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      let rows = (1...9).map {
        LookRow("Row \($0)", $0 == 8 ? "Links, contents, comments, fields, attachments" : "Yes")
      }
      let message = "“Nora Ellis” is blacked out, but can still be read on pages 1, 2, 3 and 4."
      model.sheet = .lastLook(.attention(rows, message: message, steps: [.blackOut, .leaveOut(page: 1)]))
      hand.settle(0.5)
      let window = CGRect(origin: .zero, size: hand.window.frame.size)
      for name in ["Close", "Black out there too", "Leave page 1 out", "Send anyway…", "Save anyway…", "More below"] {
        let button = try #require(hand.frame(of: name), "\(name)")
        #expect(window.contains(button), "\(name) \(button)")
      }
    }
  }

  @Test("The last look can be left with the pointer at any time, and says how far it is")
  func leavingTheSlip() async throws {
    try await Desk.report(14) { desk in
      desk.model.add(
        .blackout(CGRect(x: 60, y: 60, width: 90, height: 20)), to: desk.pages[0].id)
      desk.hand.command("s", .shift)
      #expect(desk.model.sheet == .lastLook(.working))
      #expect(desk.hand.wait(40) { desk.model.lookProgress != nil })
      let progress = try #require(desk.model.lookProgress)
      #expect(progress.count == 14 && (1...14).contains(progress.page))
      #expect(desk.hand.press("Close"))
      #expect(desk.model.sheet == nil && desk.model.lookProgress == nil)
      desk.hand.settle(0.5)
      #expect(desk.model.sheet == nil, "and the copy isn't made after all")
      desk.model.putBack(try #require(desk.marks().first).id)
      // The finished one has the same way back.
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Close"))
      #expect(desk.model.sheet == nil && desk.model.copyToSend == nil)
    }
  }

  @Test("Of a document without blanks the last look doesn't say that none are left")
  func unknownBlanks() async throws {
    try await Desk.work(.statement) { desk in
      #expect(desk.desk.margin.head.title == "One page")
      desk.hand.command("s", .shift)
      #expect(desk.model.lookLines == ["Pages", "Size"])
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      guard case .lastLook(.ready(let rows)) = desk.model.sheet else {
        return #expect(Bool(false), "it isn't ready")
      }
      #expect(rows.map(\.label) == ["Pages", "Size"], "nothing is said about what isn’t there")
    }
  }

  @Test("The last look names what a copy can't take along, also for some pages and for a locked file")
  func whatStaysBehind() async throws {
    try await Desk.work(.nothing) { desk in
      let document = try #require(PDFDocument(data: Papers.report(3)))
      let (first, second) = (try #require(document.page(at: 0)), try #require(document.page(at: 1)))
      let link = PDFAnnotation(
        bounds: CGRect(x: 72, y: 600, width: 60, height: 14), forType: .link, withProperties: nil)
      link.url = URL(string: "https://example.com")
      let field = PDFAnnotation(
        bounds: CGRect(x: 72, y: 500, width: 60, height: 14), forType: .widget, withProperties: nil)
      (field.widgetFieldType, field.fieldName) = (.text, "Name")
      let comment = PDFAnnotation(
        bounds: CGRect(x: 72, y: 400, width: 20, height: 20), forType: .text, withProperties: nil)
      comment.contents = "Too dear."
      first.addAnnotation(link)
      first.addAnnotation(field)
      second.addAnnotation(comment)
      let contents = PDFOutline()
      let chapter = PDFOutline()
      chapter.label = "Part 2"
      chapter.destination = PDFDestination(page: second, at: .zero)
      contents.insertChild(chapter, at: 0)
      document.outlineRoot = contents
      let locked = try #require(
        document.dataRepresentation(options: [
          PDFDocumentWriteOption.userPasswordOption: "sesame",
          PDFDocumentWriteOption.ownerPasswordOption: "sesame",
        ]))
      let file = try desk.files.add(locked, named: "Report.pdf")
      desk.hand.controller.open(file)
      desk.hand.settle(0.6)
      desk.hand.type("sesame")
      desk.hand.press(.enter)
      #expect(desk.hand.wait { desk.hand.controller.model != nil })
      desk.hand.waitUntilSharp()

      @MainActor func row(_ open: () -> Void) -> String? {
        open()
        let lines = desk.model.lookLines
        #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
        guard case .lastLook(let state) = desk.model.sheet else { return nil }
        desk.hand.press(.escape)
        switch state {
        case .ready(let rows), .attention(let rows, _, _):
          #expect(rows.map(\.label) == lines)
          return rows.first { $0.label == "Stays behind" }?.value
        case .working, .failed: return nil
        }
      }
      #expect(
        row { desk.hand.command("s", .shift) }
          == "Links, contents, comments, fields, password")
      desk.hand.click(Desk.small(1))
      desk.hand.settle(0.3)
      #expect(row { desk.hand.choose("Save Page as PDF…") } == "Contents, comments, password")
    }
    try await Desk.work(.statement) { desk in
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      guard case .lastLook(.ready(let rows)) = desk.model.sheet else {
        return #expect(Bool(false), "it isn't ready")
      }
      #expect(!rows.contains { $0.label == "Stays behind" }, "nothing is lost")
    }
  }

  @Test("Pages of their own are called by the numbers they have in the window")
  func numbersOfChosenPages() async throws {
    try await Desk.work(.agreement) { desk in
      // The cat is covered in the notes, and named on page 2 as well.
      desk.model.go(to: desk.pages[2].id)
      desk.hand.waitUntilSharp()
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(2, 60, 229), to: desk.hand.onPage(2, 84, 229))
      #expect(desk.marks(2).compactMap { $0.blackout?.text } == ["Olive"])
      desk.model.select(pages: [desk.pages[1].id, desk.pages[2].id])
      #expect(desk.hand.choose("Save 2 Pages as PDF…"))
      #expect(desk.hand.wait(40) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(let rows, let message, _)) = desk.model.sheet else {
        return #expect(desk.model.sheet == nil, "it should have said something")
      }
      #expect(rows.contains(LookRow("Also written", "Page 2", needsLook: true, step: .show(page: 2))))
      #expect(message.contains("can still be read on page 2"))
    }
  }

  @Test("A copy that still says what was blacked out isn't let go")
  func stopped() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[0]
      // As if someone had covered the number, but in the wrong place.
      desk.model.add(
        .blackout(CGRect(x: 60, y: 560, width: 80, height: 20), text: "5550104728"), to: page.id)
      desk.model.send()
      #expect(desk.hand.wait(30) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.failed(let message, let canRetry, let step)) = desk.model.sheet else {
        return #expect(Bool(false), "it was let through")
      }
      // It says where, and not what: people send a picture of this to whoever may help.
      #expect(message.hasPrefix("A number you blacked out on page 1 can still be read on the same page."), "\(message)")
      #expect(!message.contains("5550104728") && message.contains("Black it out there too"))
      #expect(step == .show(page: 1) && desk.hand.frame(of: "Show page 1") != nil)
      #expect(desk.model.copyToSend == nil)
      // The same pages would only be stopped again.
      desk.hand.settle(0.4)
      #expect(!canRetry && desk.hand.frame(of: "Try again") == nil)
      let place = desk.files.folder.appending(path: "Never.pdf")
      desk.model.save(to: place)
      #expect(!FileManager.default.fileExists(atPath: place.path))
      desk.hand.press(.enter)
      #expect(desk.model.sheet == nil && desk.model.currentPage == page.id, "Return goes to the page that it is about")
    }
  }

  @Test("The copy is never saved over the original, and the last look says why")
  func overOriginal() async throws {
    try await Desk.work(.statement) { desk in
      let before = try Data(contentsOf: desk.files.statement)
      desk.hand.command("s")
      #expect(desk.model.aim == .save)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      desk.hand.save(to: desk.files.statement)
      #expect(try Data(contentsOf: desk.files.statement) == before)
      #expect(
        desk.model.lookProblem
          == Words.Saying("It wasn’t saved.", Problem.wouldReplaceSource.localizedDescription))
      #expect(desk.model.message == nil, "nothing is said behind the last look")
      // Another name can be chosen at once.
      let place = desk.files.folder.appending(path: "Another.pdf")
      desk.hand.save(to: place)
      #expect(FileManager.default.fileExists(atPath: place.path))
      #expect(desk.model.sheet == nil && desk.model.lookProblem == nil)
      #expect(desk.model.message?.title.hasPrefix("Saved as “Another” in “") == true)
      #expect(desk.model.message?.action == "Show in Finder")
      #expect(desk.model.sentAt == nil, "a file on this Mac wasn't sent to anyone")
    }
  }

  // MARK: Handing it over

  /// Any of the Mac's services. Only its name matters, and it is never used.
  private var service: NSSharingService {
    NSSharingService(title: "Test", image: NSImage(), alternateImage: nil) {}
  }

  /// SECURITY.md says it of any file that was opened, and this one is open in the window beside it.
  @Test("A copy is never saved over a file that is open in another window, or was added there")
  func otherWindowsFile() async throws {
    try await Shelf.work { shelf in
      let files = shelf.files
      let sitting = shelf.sit()
      let other = sitting.window()
      other.open(files.statement)
      other.model.insert([files.invoice], at: 1)
      #expect(other.wait { other.model.packet.sources.count == 2 })
      sitting.hand.open(files.agreement)
      for file in [files.statement, files.invoice] {
        let before = try Data(contentsOf: file)
        sitting.hand.command("s")
        #expect(sitting.hand.wait(20) { sitting.model.copyToSend != nil })
        sitting.hand.save(to: file)
        #expect(try Data(contentsOf: file) == before)
        #expect(sitting.model.lookProblem?.detail == Problem.wouldReplaceSource.localizedDescription)
        sitting.model.closeSheet()
      }
      other.close()
      sitting.hand.command("s")
      #expect(sitting.hand.wait(20) { sitting.model.copyToSend != nil })
      sitting.hand.save(to: files.invoice)
      #expect(sitting.model.sheet == nil, "it isn't open any more")
    }
  }

  enum Arrival: CaseIterable, Sendable {
    /// The Keychain answers while the last look is open.
    case storeOpensLate
    /// *Continue* was pressed, and Command-S before the work was there.
    case carriedOn
  }

  /// The black areas come back to the page while a copy without them waits to go out.
  @Test("A copy that was made before earlier work came back is made again", arguments: Arrival.allCases)
  func staleCopy(_ arrival: Arrival) async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let page = first.model.packet.pages[0]
      first.model.add(.blackout(CGRect(x: 60, y: 60, width: 480, height: 660)), to: page.id)
      #expect(first.quit())
      var file = shelf.files.agreement
      let keys = LateKeys(shelf.place.keys)
      if arrival == .storeOpensLate { shelf.place.keys = keys } else { file = try shelf.copy(file, to: "Copy.pdf") }

      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.heldDetailCount == 0)
      var old: CheckedCopy?
      switch arrival {
      case .storeOpensLate:
        second.hand.command("s")
        #expect(second.hand.wait(20) { second.model.copyToSend != nil })
        old = second.model.copyToSend
        keys.agree()
        second.keeper.openStore(.explain)
      case .carriedOn:
        second.model.endQuestion(.action)
        second.model.send(aim: .save)
      }
      #expect(second.hand.wait(20) { second.model.heldDetailCount == 1 })
      #expect(second.model.copyToSend == nil, "not before there is another one")
      #expect(second.hand.wait(40) { second.model.copyToSend != nil })
      #expect(second.model.copyToSend?.id != old?.id)
      let place = shelf.files.folder.appending(path: "Out.pdf")
      second.hand.save(to: place)
      let words = try #require(PDFDocument(url: place)?.page(at: 0)).string ?? ""
      #expect(!words.contains("Rental") && !words.contains("rent"), "\(words.prefix(60))")

      // The second lock: whatever puts other work there, what is in the last look isn't it any more.
      second.model.send(aim: .save)
      #expect(second.hand.wait(40) { second.model.copyToSend != nil })
      _ = second.model.replacePages(with: second.model.file.packet)
      #expect(second.model.copyToSend == nil)
    }
  }

  @Test("The ways to send it open at the button, and when one fails the last look says so")
  func sharing() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Send anyway…"))
      let (picker, place) = try #require(desk.hand.shared.last)
      let button = try #require(desk.hand.frame(of: "Send anyway…"))
      #expect(place.isNear(button, within: 2))
      #expect(try Data(contentsOf: picker.file) == desk.model.copyToSend?.data)
      picker.sharingService(
        service, didFailToShareItems: [], error: CocoaError(.userCancelled))
      #expect(desk.model.lookProblem == nil, "that was the person")

      desk.hand.press("Send anyway…")
      let second = try #require(desk.hand.shared.last?.picker)
      second.sharingService(service, didFailToShareItems: [], error: CocoaError(.fileReadUnknown))
      #expect(desk.model.lookProblem?.title == "It wasn’t sent.")
      #expect(desk.model.copyToSend != nil && desk.model.sentAt == nil)
      desk.hand.press("Send anyway…")
      desk.hand.shared.last?.picker.sharingService(service, didShareItems: [])
      #expect(desk.model.sheet == nil && desk.model.sentAt != nil)
      #expect(desk.model.message?.title == "Your copy was handed to Test.")
      #expect(desk.model.message?.detail == "Your document stays here as it is.")
    }
  }

  @Test("What is open when a copy has arrived stays open, and the file is there until then")
  func slowSharing() async throws {
    try await Desk.work(.statement) { desk in
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Send…"))
      let picker = try #require(desk.hand.shared.last?.picker)
      desk.hand.press(.escape)
      desk.model.choose(.sign)
      #expect(desk.model.sheet == .signature(nil))
      picker.sharingService(service, didShareItems: [])
      #expect(desk.model.sheet == .signature(nil) && desk.model.sentAt != nil)
      desk.model.closeSheet()
      // From here on it isn't what was sent any more.
      desk.model.turnPages([desk.pages[0].id])
      #expect(desk.model.sentAt == nil)

      desk.hand.settle(0.4)
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Send…"))
      let last = try #require(desk.hand.shared.last?.picker)
      desk.hand.close()
      desk.hand.settle(0.5)
      #expect(FileManager.default.fileExists(atPath: last.file.path), "it may still be read")
      try FileManager.default.removeItem(at: last.file.deletingLastPathComponent())
    }
  }

  @Test("Giving up the list of ways leaves a copy alone that is still on its way")
  func twoTransfers() async throws {
    try await Desk.work(.statement) { desk in
      let controller = desk.hand.controller
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Send…"))
      let first = try #require(desk.hand.shared.last?.picker)
      first.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: service)
      #expect(desk.hand.press("Send…"))
      let second = try #require(desk.hand.shared.last?.picker)
      #expect(first !== second && controller.sharing.count == 2)
      second.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: nil)
      desk.hand.settle(1.4)
      #expect(!FileManager.default.fileExists(atPath: second.file.path))
      #expect(FileManager.default.fileExists(atPath: first.file.path))
      // Somebody has to be there to hear that it has arrived.
      #expect(controller.sharing.count == 1 && controller.sharing.first === first)
      first.sharingService(service, didShareItems: [])
      #expect(desk.model.sentAt != nil && desk.model.sheet == nil && controller.sharing.isEmpty)
      #expect(FileManager.default.fileExists(atPath: first.file.path), "it may still be read")
      try FileManager.default.removeItem(at: first.file.deletingLastPathComponent())
    }
  }

  @Test("Files that are read while the last look is open are added once it is closed")
  func addingUnderTheSlip() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("s", .shift)
      desk.model.insert([desk.files.form], at: 1)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      desk.hand.settle(0.5)
      #expect(desk.pages.count == 3 && desk.model.copyToSend?.pages.count == 3)
      desk.hand.press(.escape)
      #expect(desk.hand.wait { desk.pages.count == 4 })
    }
  }

  @Test("Files for other apps can only be read by this person, and are deleted")
  func outbox() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let packet = Packet(try SourceFile(opening: files.statement))
    let copy = try CheckedCopy.make(of: packet.pages, hidden: .now(in: packet))
    let root = files.folder.appending(path: "Copies")
    let outbox = Outbox(in: root)
    let file = try outbox.file(for: copy, named: copy.hidden.name("Statement"))
    #expect(file.lastPathComponent == "Statement.pdf")
    #expect(try Data(contentsOf: file) == copy.data)
    func rights(_ url: URL) throws -> Int? {
      try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
    #expect(try rights(file) == 0o600)
    #expect(try rights(file.deletingLastPathComponent()) == 0o700)
    outbox.empty()
    #expect(!FileManager.default.fileExists(atPath: file.path) && !outbox.hasFiles)
    // What somebody has taken isn't taken away from them, unless it is to be forgotten.
    let taken = try outbox.file(for: copy, named: copy.hidden.name("Statement"))
    outbox.delete(taken, after: .seconds(60))
    outbox.empty()
    #expect(FileManager.default.fileExists(atPath: taken.path) && outbox.hasFiles)
    outbox.deleteAll()
    #expect(!FileManager.default.fileExists(atPath: taken.path) && !outbox.hasFiles)
    _ = try outbox.file(for: copy, named: copy.hidden.name("Left behind"))
    Outbox.clear(root)
    #expect(!FileManager.default.fileExists(atPath: root.path))
  }

  @Test(
    "Names of files",
    arguments: [
      ("Rental agreement", "Rental agreement.pdf"), ("a/b:c", "a b c.pdf"), ("...", "Copy.pdf"),
      ("", "Copy.pdf"), (".hidden", "hidden.pdf"), ("two\nlines", "two lines.pdf"),
    ])
  func names(name: String, file: String) {
    #expect(Outbox.fileName(for: name) == file)
  }

  @Test("However long a name is, the number at its end stays")
  func longNames() {
    let name = String(repeating: "Long ", count: 50)
    let files = ["", " 2", " 999"].map { Outbox.fileName(for: name, ending: $0) }
    #expect(Set(files).count == 3 && files.allSatisfy { $0.count <= 124 })
    #expect(files[1].hasSuffix(" 2.pdf") && files[2].hasSuffix(" 999.pdf"))
    #expect(Outbox.fileName(for: "Report", ending: " 2") == "Report 2.pdf")
  }

  @Test("The password of a saved copy is forgotten when the window for saving closes")
  func passwordIsForgotten() async throws {
    try await Desk.work(.statement) { desk in
      let controller = desk.hand.controller
      controller.onPanel = { _ in }
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      controller.chooseWhereToSave()
      let choices = try #require(controller.saveChoices)
      choices.choice.password = "seven quiet harbours"
      // Given up, because a panel that wasn't shown would save in the person's own folder.
      controller.onAnswer?(.cancel)
      #expect(controller.saveChoices == nil && choices.choice.password.isEmpty)
      #expect(controller.panel == nil && controller.onAnswer == nil)
    }
  }

  @Test("Sizes and pages, the way the last look says them")
  func lookWords() {
    let words = Words.english.look
    #expect(words.bytes(246_900, true) == "247 KB, fits in an email")
    #expect(words.bytes(40, true) == "1 KB, fits in an email")
    #expect(words.bytes(1_240_000, true) == "1.2 MB, fits in an email")
    #expect(words.bytes(34_000_000, false) == "34 MB, large for an email")
    #expect(words.pageNames([2]) == "Page 2")
    #expect(words.pageNames([1, 2, 5]) == "Pages 1, 2 and 5")
    #expect(words.pageNames([1, 2, 3, 4, 5]) == "5 pages")
    #expect(words.areas(1, true) == "1 area, gone and checked" && words.areas(1_200, false) == "1,200 areas")
  }

  @Test("The last look lies beside the first page, in the place of the margin, and a press on the paper leaves it")
  func lookBesideThePaper() async throws {
    for size in [CGSize(width: 900, height: 600), CGSize(width: 1440, height: 900), CGSize(width: 2505, height: 1303)] {
      for kind in [Desk.Kind.form, .statement] {
        try await Desk.work(kind, size: size) { desk in
          let (hand, model) = (desk.hand, desk.model)
          hand.waitUntilSharp()
          let zoom = desk.desk.currentLayout.zoom
          #expect(hand.press("Send a copy"))
          #expect(hand.wait(20) { model.copyToSend != nil })
          hand.settle(0.5)
          let hasBlanks = kind == .form
          let state = hand.controller.state
          let place = LookPlace(beside: desk.desk.place, under: state.deskTop, in: state.size)
          // The paper keeps its size and makes room. What is seen of it ends where the look begins.
          let paper = try #require(desk.desk.sheet(of: desk.pages[0].id)).frame
          let corner = desk.desk.view.convert(CGPoint(x: paper.maxX, y: paper.minY), to: nil)
          let seen = desk.desk.scrollView.convert(desk.desk.scrollView.contentView.frame, to: nil)
          #expect(desk.desk.currentLayout.zoom == zoom)
          if let above = place.above {
            // It stands at the right edge as the margin does where they don't fit beside each other.
            #expect(seen.maxX <= place.frame.minX + 0.5, "\(seen) under \(place.frame)")
            #expect(place.frame.maxX == size.width && place.frame.minY == state.deskTop)
            #expect(abs(place.frame.minY + above - (size.height - corner.y)) < 1 && place.paperTop == 0)
            #expect(corner.x > place.frame.minX, "the paper goes on, and is scrolled to")
          } else {
            #expect(abs(place.frame.minY - (size.height - corner.y)) < 1 && place.paperTop == 0)
            #expect(abs(place.frame.minX - corner.x) < 1)
          }
          let save = try #require(hand.frame(of: hasBlanks ? "Save anyway…" : "Save…"))
          #expect(place.frame.insetBy(dx: 18, dy: 18).contains(save), "\(save) in \(place.frame)")
          let close = try #require(hand.frame(of: "Close"))
          #expect(abs(close.midX - (place.frame.maxX - 16)) < 1)
          // In it nothing happens, and beside it one is back.
          hand.settle(NSEvent.doubleClickInterval)
          hand.click(CGPoint(x: place.frame.midX, y: place.frame.maxY - 150))
          hand.settle(0.1)
          #expect(model.sheet != nil)
          hand.settle(NSEvent.doubleClickInterval)
          hand.click(CGPoint(x: min(corner.x, place.frame.minX) - 200, y: place.frame.midY))
          hand.settle(0.1)
          #expect(model.sheet == nil && model.copyToSend == nil)
        }
      }
    }
  }

  /// The space after a letter that Core Graphics writes in another way is a text of its own in a copy that is a picture.
  @Test(
    "A page can go whatever its words end with, with something black, changed, cropped or whited out",
    arguments: ["black", "changed", "cropped", "whited out"])
  func wordsThatEndInOtherLetters(what: String) async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let lines = [
        "Die Miete beträgt 850 € im Monat", "Le loyer est de 850 € par mois", "Договор аренды жилого помещения",
        "Strony będą się kontaktować pocztą elektroniczną", "Ο εκμισθωτής παραδίδει το διαμέρισμα στον μισθωτή",
        "A → B is the way", "Open Settings → General → Address",
      ]
      let page: [CoverDesk.Print] =
        [("Agreement", 72, 740)] + lines.enumerated().map { ($1, 72, 700 - CGFloat($0) * 24) }
      try #require(hand.open(desk.files.add(CoverDesk.pdf([page, [("Another page", 72, 700)]]), named: "Rent.pdf")))
      let model = desk.model
      #expect(hand.wait(20) { !hand.desk.wordsAreMissing })
      let id = desk.pages[0].id
      let word = try #require(model.texts.words(on: desk.pages[0]).first { $0.text == "Agreement" }).area
      let place = hand.onPage(0, word.midX, 792 - word.midY)
      switch what {
      case "black":
        model.choose(.blackOut)
        hand.drag(
          from: hand.onPage(0, word.minX + 2, 792 - word.midY), to: hand.onPage(0, word.maxX - 2, 792 - word.midY))
        try #require(desk.pages[0].hasBlackout)
      case "changed":
        model.choose(.editText)
        hand.click(place)
        hand.command("a")
        hand.type("Contract")
        hand.press(.escape)
      case "cropped": model.change { try $0.crop([id: CGRect(x: 40, y: 100, width: 500, height: 680)]) }
      default: model.add(.whiteOut(word.insetBy(dx: -1, dy: -1), paper: .white), to: id)
      }
      model.choose(nil)
      model.send(aim: .save)
      #expect(hand.wait(40) { model.sheet != .lastLook(.working) })
      let copy = try #require(model.copyToSend, "\(model.sheet as Any)")
      let said = PDFDocument(data: copy.data)?.string ?? ""
      #expect(said.contains("€ im Monat") && said.contains("Agreement") == (what == "cropped"), "\(said)")
      model.leaveSheet()
      let folder = desk.files.folder.appending(path: "Parts")
      model.split(.every(1), to: folder)
      #expect(hand.wait(40) { (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count == 2 })
    }
  }
}
