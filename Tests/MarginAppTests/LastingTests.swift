import AppKit
import DeskKit
import MarginCore
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginUI
@testable import PrivateStore

// Work that is still there after the app has quit.

extension WindowTests {
  @Test("After quitting, everything is as it was, and undo starts afresh")
  func lasting() async throws {
    try await Shelf.work { shelf in
      let files = shelf.files
      let photo = try files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      #expect(first.hand.open(files.agreement))
      let hand = first.hand
      hand.type("t")
      hand.click(hand.onPage(0, 442, 411))
      hand.type("Keys at 9?")
      hand.press(.escape)
      hand.type("b")
      hand.wait { !hand.desk.wordsAreMissing }
      hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
      hand.model.holdBack([hand.model.packet.pages[2].id])
      hand.model.turnPages([hand.model.packet.pages[1].id])
      hand.model.insert([files.form, photo], at: 2)
      #expect(hand.wait { hand.model.packet.pages.count == 4 })
      first.app.person.set([.name: "Nora Ellis", .city: "Port Ellery"])
      first.app.person.add(Writing.signature.strokes)
      hand.model.sign(
        .point(CGPoint(x: 100, y: 300), page: hand.model.packet.pages[1].id))
      let work = hand.model.packet.savedWork
      let signatures = first.app.person.signatures
      // At once, with the last changes still warm.
      #expect(first.quit())

      let second = shelf.sit()
      #expect(second.state.recents.map(\.name) == ["Rental agreement"])
      #expect(second.state.recents.first?.image != nil)
      #expect(second.app.person.details == [.name: "Nora Ellis", .city: "Port Ellery"])
      #expect(second.app.person.signatures == signatures)
      #expect(second.hand.open(files.agreement))
      #expect(second.model.question == nil && second.model.message == nil, "without a word")
      #expect(second.model.packet.savedWork == work)
      #expect(!second.model.packet.canUndo && !second.model.packet.canRedo)
      #expect(second.model.packet.heldBack.count == 2)
      #expect(second.waitUntilKept() && second.bar == "Saved")

      // What was added can still be drawn and sent.
      second.model.send()
      #expect(second.hand.wait(40) { second.model.copyToSend != nil })
      let copy = try #require(second.model.copyToSend.flatMap { PDFDocument(data: $0.data) })
      #expect(copy.pageCount == 4)
    }
  }

  @Test("A photo that was opened comes back with its marks")
  func lastingPhoto() async throws {
    try await Shelf.work { shelf in
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      #expect(first.hand.open(photo))
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      #expect(second.hand.open(photo) && second.hand.boxes() == [box])
      #expect(second.model.packet.pages[0].picture != nil)
    }
  }

  @Test("Blanks that were added or ignored are still so")
  func lastingBlanks() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      #expect(first.hand.open(shelf.files.statement))
      let page = first.model.packet.pages[0]
      first.model.addBlank(at: CGPoint(x: 200, y: 150), on: page)
      #expect(first.hand.wait { first.model.blanks(on: page.id).count == 1 })
      first.hand.type("Paid")
      first.hand.press(.escape)
      let blanks = first.model.blanks(on: page.id)
      #expect(first.quit())
      let second = shelf.sit()
      #expect(second.hand.open(shelf.files.statement))
      #expect(second.model.blanks(on: page.id) == blanks)
      #expect(second.model.answer(in: BlankPlace(page: page.id, blank: blanks[0].id)) != nil)
    }
  }

  @Test("No copy goes over a file that was added, also after the document was opened again")
  func addedFilesAreSafe() async throws {
    try await Shelf.work { shelf in
      let files = shelf.files
      let photo = try files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      #expect(first.hand.open(files.agreement))
      first.model.insert([files.form, files.invoice, photo], at: 1)
      #expect(first.hand.wait { first.model.packet.pages.count == 6 })
      #expect(first.quit())

      // Two of them have moved meanwhile.
      let moved = files.folder.appending(path: "Moved.pdf")
      try FileManager.default.moveItem(at: files.invoice, to: moved)
      let movedPhoto = files.folder.appending(path: "Moved.jpg")
      try FileManager.default.moveItem(at: photo, to: movedPhoto)
      for _ in 0..<2 {
        let second = shelf.sit()
        #expect(second.hand.open(files.agreement) && second.model.packet.pages.count == 6)
        for file in [files.form, movedPhoto, moved, files.agreement] {
          let before = try Data(contentsOf: file)
          #expect(throws: Problem.wouldReplaceSource) {
            try second.model.packet.save(Data([1]), to: file)
          }
          #expect(try Data(contentsOf: file) == before)
        }
        second.drawBox()
        #expect(second.quit())
      }
      // Any other may be replaced.
      let third = shelf.sit()
      #expect(third.hand.open(files.agreement))
      try third.model.packet.save(Data([1]), to: files.statement)
      #expect(try Data(contentsOf: files.statement) == Data([1]))
    }
  }

  @Test("A file that the document was compared with isn't written over in a later sitting either")
  func comparedFileIsSafe() async throws {
    try await Shelf.work { shelf in
      let files = shelf.files
      let first = shelf.sit()
      #expect(first.hand.open(files.agreement))
      first.drawBox()
      first.waitUntilKept()
      first.model.compare(with: files.statement)
      #expect(first.hand.wait(20) { first.model.packet.isOriginal(files.statement) })
      #expect(first.quit())
      let second = shelf.sit()
      #expect(second.hand.open(files.agreement))
      #expect(throws: Problem.wouldReplaceSource) {
        try second.model.packet.save(Data([1]), to: files.statement)
      }
      #expect(second.quit())
    }
  }

  /// The record of a photo is gone. The agreement itself and what was done on it are whole.
  @Test("A file that is missing among the added ones takes only its own pages with it, and is mentioned")
  func addedFileIsMissing() async throws {
    try await Shelf.work { shelf in
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      first.model.insert([photo], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      first.waitUntilKept()
      #expect(first.quit())
      let records = shelf.place.folder.appending(path: "records")
      for name in shelf.names("records") {
        let record = records.appending(path: name)
        if try Data(contentsOf: record)[10] == Kind.attachment.rawValue {
          try FileManager.default.removeItem(at: record)
        }
      }

      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.boxes() == [box] && second.model.packet.pages.count == 3)
      #expect(second.model.message?.title == "“Photo” can’t be brought back.")
      #expect(second.waitUntilKept())
      #expect(try second.documents.count == 2, "what was kept is as it was")
      #expect(second.quit())
      // Said once, and not asked about.
      let third = shelf.sit()
      #expect(third.state.recents.count == 1)
      third.hand.open(shelf.files.agreement)
      #expect(third.hand.boxes() == [box])
      #expect(third.model.question == nil && third.model.message == nil)
    }
  }

  /// A picture from a mail or a web page has no file. What was read is a copy that goes when the app quits.
  @Test("What was dropped without a file can be opened again with its work", arguments: ["pdf", "jpg"])
  func droppedWithoutAFile(_ ending: String) async throws {
    try await Shelf.work { shelf in
      let folder = try DroppedFiles.newFolder()
      defer { try? FileManager.default.removeItem(at: folder) }
      let file = folder.appending(path: "From a mail.\(ending)")
      try (ending == "pdf" ? Papers.agreement() : #require(Papers.photo())).write(to: file)
      let first = shelf.sit()
      first.hand.open(file)
      let box = first.drawBox()
      first.waitUntilKept()
      #expect(first.quit())
      // Only this folder is deleted here, as quitting does with all of them.
      try FileManager.default.removeItem(at: folder)

      for _ in 0..<2 {
        let sitting = shelf.sit()
        sitting.windows.open(try #require(sitting.windows.recents.documents.first))
        #expect(sitting.hand.wait { sitting.hand.controller.model != nil })
        let place = sitting.model.url
        #expect(sitting.hand.boxes() == [box] && sitting.model.question == nil && sitting.said.isEmpty)
        #expect(sitting.model.name == "From a mail" && Outbox.holds(place))
        sitting.hand.settle(1)
        #expect(sitting.quit())
        #expect(try shelf.inStore { try await $0.documents().count } == 1)
        try FileManager.default.removeItem(at: place.deletingLastPathComponent())
      }
      // It goes with the rest when it is forgotten.
      let last = shelf.sit()
      let document = try #require(last.windows.recents.documents.first)
      #expect(last.finish { try await last.windows.forget(document.id) } == nil)
      #expect(shelf.names("records").isEmpty)
    }
  }

  @Test("Looking at earlier work doesn't change when it was done")
  func dateOfWork() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      let month = Date().addingTimeInterval(-30 * 86_400)
      first.model.changedAt = month
      #expect(first.quit())
      // Once as it is, and once as the first version kept it, which only knew when it was saved.
      for isOld in [false, true] {
        if isOld {
          shelf.place.options.now = { month }
          try shelf.inStore { store in
            let document = try #require(try await store.documents().first)
            let file = try OpenedFile(url: shelf.files.agreement, contents: Data(contentsOf: shelf.files.agreement))
            let work = try await store.resume(document.id, in: file, as: WorkState.self)
            var state = try #require(work.restored)
            state.glance.changedAt = nil
            work.update(state)
            try await work.close()
          }
          shelf.place.options.now = { Date() }
        }
        let second = shelf.sit()
        second.hand.open(shelf.files.agreement)
        second.hand.settle(1)
        #expect(second.quit())
        let third = shelf.sit()
        third.hand.open(copy)
        let asked = try #require(third.model.question).message().title
        #expect(!asked.contains("today") && asked.contains(" on "), "\(asked)")
        #expect(third.quit())
      }
    }
  }

  @Test("A clock that was set back mixes nothing up")
  func clockSetBack() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      shelf.place.options.now = { Date().addingTimeInterval(-400 * 86_400) }
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      second.drawBox(300)
      let form = second.window()
      form.open(shelf.files.statement)
      form.settle(1)
      #expect(second.quit())
      shelf.place.options.now = { Date() }
      let third = shelf.sit()
      #expect(third.state.recents.map(\.name).first == "Statement")
      third.hand.open(shelf.files.agreement)
      #expect(third.hand.boxes().count == 2)
    }
  }

  @Test("The list of recent documents and the settings follow what is done in another window")
  func listsFollow() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let settings = SettingsWindow(
        engines: sitting.app.engines, person: sitting.app.person, windows: sitting.windows)
      let window = settings.make()
      let other = sitting.window()
      #expect(sitting.hand.open(shelf.files.statement))
      @MainActor func status() -> String? { other.controller.state.recents.first?.status }
      #expect(sitting.hand.wait { status() == "Opened today" })
      sitting.model.add(
        .blackout(CGRect(x: 60, y: 60, width: 90, height: 20)),
        to: sitting.model.packet.pages[0].id)
      #expect(sitting.hand.wait { status() == "One area blacked out, opened today" })

      // This is what the Mac says when one clicks the window.
      #expect(settings.state.documents.isEmpty)
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
      #expect(sitting.hand.wait { settings.state.documents.map(\.detail) == ["One area blacked out, opened today"] })
      #expect(settings.state.documents.map(\.isOpen) == [true])

      // A press on it opens it with the work on it.
      sitting.hand.controller.window?.performClose(nil)
      #expect(sitting.hand.wait { !sitting.windows.all.contains { $0.model != nil } })
      settings.open(settings.state.documents[0].id)
      #expect(sitting.hand.wait { sitting.windows.all.contains { $0.model?.packet.pages[0].marks.count == 1 } })
    }
  }

  // MARK: When it is kept

  @Test("The bar says it is saved only when it is, and a change is kept within about a second")
  func standing() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      #expect(sitting.waitUntilKept())
      // The picture of the first page may still be on its way.
      sitting.hand.settle(1)
      #expect(sitting.waitUntilKept())
      let before = shelf.writes.count(.document)
      let start = ContinuousClock.now
      sitting.drawBox()
      #expect(sitting.bar != "Saved", "at once")
      #expect(sitting.waitUntilKept())
      let time = ContinuousClock.now - start
      // 0.7 seconds and the save itself, on a Mac that may be busy with something else.
      #expect(time < .seconds(2.5), "\(time)")
      #expect(shelf.writes.count(.document) > before)
      let state = try sitting.ask { work in
        let document = try #require(try await work.documents().first)
        return try await work.glance(at: document.id)
      }
      #expect(state.hasWork)
    }
  }

  @Test("Typing and dragging are saved now and then, and the bar stays as it is meanwhile")
  func fewSaves() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.form)
      sitting.hand.settle(1.2)
      sitting.waitUntilKept()
      shelf.writes.forget()
      var said: [String] = []
      sitting.hand.press(.tab)
      let start = Date()
      var last = start
      var longest = 0.0
      for letter in "Nora Ellis of Port Ellery, and Olive the cat" {
        sitting.hand.type(String(letter))
        sitting.hand.settle(0.03)
        if said.last != sitting.bar { said.append(sitting.bar) }
        longest = max(longest, Date().timeIntervalSince(last))
        last = Date()
      }
      let seconds = Date().timeIntervalSince(start)
      sitting.waitUntilKept()
      #expect(shelf.writes.count(.document) <= Int(seconds / 0.7) + 2)
      // On a very busy Mac there can be pauses, and then it is kept in between.
      if longest < 1 { #expect(said == [""]) }
    }
  }

  @Test("A file that was added is written once, and not with every save")
  func attachedOnce() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.model.insert([shelf.files.form], at: 1)
      #expect(sitting.hand.wait { sitting.model.packet.pages.count == 4 })
      sitting.waitUntilKept()
      for x in [100.0, 200, 300] {
        sitting.drawBox(x)
        sitting.waitUntilKept()
      }
      // Taken away and brought back, it is still the same file.
      for _ in 0..<4 { sitting.hand.command("z") }
      sitting.waitUntilKept()
      for _ in 0..<4 { sitting.hand.command("z", .shift) }
      sitting.waitUntilKept()
      #expect(shelf.writes.count(.attachment) == 1)
      #expect(sitting.quit())

      // Nothing needs it any more once it can't be undone.
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      #expect(second.model.packet.pages.count == 4)
      for id in second.model.packet.pages[1...].map(\.id) { second.model.holdBack([id]) }
      second.waitUntilKept()
      #expect(shelf.writes.count(.attachment) == 1)
    }
  }

  @Test("Quitting in the middle of a word keeps the letters that are there")
  func middleOfAWord() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.form)
      first.hand.press(.tab)
      first.hand.type("Nora Ell")
      #expect(first.model.typing != nil)
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(shelf.files.form)
      #expect(second.model.packet.pages[0].marks.compactMap { $0.answer?.value } == ["Nora Ell"])
      #expect(second.model.question == nil && second.model.message == nil)
    }
  }

  // MARK: Windows

  @Test("Closing a window saves it first, and the file can be opened again at once")
  func closing() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      let box = sitting.drawBox()
      sitting.hand.window.performClose(nil)
      #expect(sitting.hand.window.isVisible, "not before it is safe")
      #expect(sitting.hand.wait { !sitting.hand.window.isVisible })
      let again = sitting.window()
      #expect(again.open(shelf.files.agreement) && again.boxes() == [box])
      // And when it is closed in a way that can't wait.
      let second = sitting.drawBox(300, on: again)
      again.close()
      let third = sitting.window()
      #expect(third.open(shelf.files.agreement) && third.boxes() == [box, second])
      #expect(third.model.message == nil)
    }
  }

  @Test("A document that is open comes forward, also if its file was renamed meanwhile")
  func openElsewhere() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.drawBox()
      sitting.waitUntilKept()
      let moved = shelf.files.folder.appending(path: "Renamed.pdf")
      try FileManager.default.moveItem(at: shelf.files.agreement, to: moved)
      let other = sitting.window()
      other.controller.open(moved)
      #expect(other.wait { other.controller.state.phase == .empty })
      #expect(other.controller.model == nil && other.controller.state.shown == nil)
      #expect(sitting.hand.boxes().count == 1)
    }
  }

  /// A newer version was downloaded over the one that is open, and is opened from Finder.
  @Test("A file that was replaced while it is open opens as it is now, beside the window with the old one")
  func replacedWhileOpen() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let sitting = shelf.sit()
      sitting.hand.open(file)
      let box = sitting.drawBox()
      sitting.waitUntilKept()
      sitting.windows.open([file])
      #expect(sitting.hand.wait(10) { sitting.windows.all.count == 1 }, "the same one comes forward")

      try Papers.report(5).write(to: file, options: .atomic)
      sitting.windows.open([file])
      #expect(sitting.hand.wait { sitting.windows.all.last?.model?.packet.pages.count == 5 })
      let new = try #require(sitting.windows.all.last?.model)
      #expect(new.question?.message().title == "This PDF has changed since you worked on it.")
      new.endQuestion(.action)
      #expect(sitting.hand.wait { new.packet.pages[0].marks.map(\.id) == [box] })
      #expect(sitting.hand.boxes() == [box] && sitting.model.packet.pages.count == 3)
      sitting.windows.open([file])
      // Until its disk has said that it is this one, there is a window for it that nobody sees.
      #expect(sitting.hand.wait(10) { sitting.windows.all.count == 2 })
      sitting.hand.settle(0.5)
      #expect(sitting.windows.all.count == 2 && sitting.windows.all.allSatisfy { $0.model != nil })
    }
  }

  /// Nora's form is done and still open. Its file is filed away under her name, and the same blank form is downloaded
  /// again for Olive. It gets the old name in the old place.
  @Test("A new form in the place of one that was filed away doesn't show the first one's answers")
  func nextPersonsForm() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.form
      let blank = try Data(contentsOf: file)
      let sitting = shelf.sit()
      sitting.hand.open(file)
      let noras = sitting.drawBox()
      sitting.waitUntilKept()
      try FileManager.default.moveItem(at: file, to: shelf.files.folder.appending(path: "Nora.pdf"))
      try blank.write(to: file)
      sitting.windows.open([file])
      #expect(sitting.hand.wait { sitting.windows.all.last?.model?.question != nil })
      #expect(sitting.windows.all.count == 2)
      #expect(sitting.windows.all.last?.model?.packet.pages[0].marks.isEmpty == true)
      #expect(sitting.hand.boxes() == [noras])
    }
  }

  // MARK: Recent documents

  /// It takes a moment to read, and someone chooses it once more from the menu.
  @Test("A large document that is chosen twice opens once", arguments: [0.0, 0.1])
  func chosenTwice(_ pause: Double) async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let page = first.model.packet.pages[0]
      first.model.change { packet in
        for number in 0..<1_600 {
          let place = CGPoint(x: 40 + number % 60 * 8, y: 60 + number / 60 * 15)
          try packet.add(.text("Note \(number)", at: place, on: page), to: page.id)
        }
      }
      first.waitUntilKept(30)
      #expect(first.quit())
      let second = shelf.sit()
      let document = try #require(second.windows.recents.documents.first)
      second.windows.open(document)
      if pause > 0 { second.hand.settle(pause) } else { #expect(second.hand.controller.model == nil) }
      second.windows.open(document)
      #expect(second.hand.wait(30) { second.hand.controller.model != nil })
      second.hand.settle(0.5)
      #expect(second.windows.all.count == 1 && second.said.isEmpty)
      #expect(second.model.packet.pages[0].marks.count == 1_600)
    }
  }

  @Test("A recent document opens with its work after quitting, wherever its file has gone")
  func recents() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      let second = first.window()
      second.open(shelf.files.statement)
      second.settle(1)
      #expect(first.quit())

      let folder = shelf.files.folder.appending(path: "Elsewhere")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.moveItem(
        at: shelf.files.agreement, to: folder.appending(path: "Lease, signed.pdf"))
      let sitting = shelf.sit()
      #expect(Set(sitting.state.recents.map(\.name)) == ["Rental agreement", "Statement"])
      let menu = NSMenu()
      sitting.app.menuNeedsUpdate(menu)
      #expect(menu.items.map(\.title) == sitting.state.recents.map(\.name), "the same list")
      let lease = try #require(sitting.state.recents.first { $0.name == "Rental agreement" })
      sitting.hand.controller.onOpenRecent(lease.id, sitting.hand.controller)
      #expect(sitting.hand.wait { sitting.hand.controller.model != nil })
      #expect(sitting.hand.boxes() == [box] && sitting.model.name == "Lease, signed")
      sitting.hand.settle(1)
      #expect(sitting.hand.wait { sitting.state.recents.first?.name == "Lease, signed" })
    }
  }

  @Test("All saved work is listed, and each row can show its file and forget its work without opening it")
  func rowsOfRecents() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      for number in 1...12 {
        first.window().open(try shelf.files.add(Papers.report(1), named: "Letter \(number).pdf"))
      }
      first.hand.settle(1)
      #expect(first.quit())

      let second = shelf.sit()
      let (hand, state) = (second.hand, second.state)
      #expect(hand.wait { state.recents.count == 12 })
      let menu = NSMenu()
      second.app.menuNeedsUpdate(menu)
      #expect(menu.items.count == 10, "the menu stays short")
      var shown: [URL] = []
      hand.controller.onReveal = { shown.append($0) }
      var chosen = "Show in Finder"
      MenuAnchor.onShow = { items in
        for case .choice(let title, _, let action) in items where title == chosen { action() }
      }
      defer { MenuAnchor.onShow = nil }
      hand.settle(0.4)
      let name = try #require(state.recents.first?.name)
      #expect(hand.press("More about “\(name)”"))
      #expect(hand.wait { shown.map(\.lastPathComponent) == [name + ".pdf"] })
      chosen = "Forget This Document…"
      #expect(hand.press("More about “\(name)”"))
      #expect(state.forgetting?.name == name && hand.controller.model == nil, "asked first")
      hand.settle(0.5)
      #expect(hand.press("Forget"))
      #expect(hand.wait { state.recents.count == 11 && !state.recents.contains { $0.name == name } })
    }
  }

  @Test("If its file is gone, it can be shown where it is, or its work forgotten")
  func missing() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      first.waitUntilKept()
      let document = try #require(try first.documents.first)
      #expect(first.quit())
      let kept = try shelf.copy(shelf.files.agreement, to: "Kept.pdf")
      try FileManager.default.removeItem(at: shelf.files.agreement)

      let second = shelf.sit()
      let hand = second.hand
      let id = try #require(second.state.recents.first?.id)
      #expect(hand.wait { second.state.recents.first?.isMissing == true }, "its row says so")
      hand.controller.onOpenRecent(id, hand.controller)
      #expect(hand.wait { second.state.shown != nil })
      #expect(second.state.shown?.title == "“Rental agreement” can’t be found.")
      #expect(second.state.phase == .empty)
      // A copy that was put somewhere else, as someone shows it in the panel.
      hand.controller.open(document, at: kept)
      #expect(hand.wait { hand.controller.model != nil })
      #expect(hand.boxes() == [box] && second.model.question == nil, "that is what was asked for")
      #expect(second.quit())

      try FileManager.default.removeItem(at: kept)
      let third = shelf.sit()
      third.hand.controller.onOpenRecent(id, third.hand.controller)
      #expect(third.hand.wait { third.state.shown != nil })
      third.state.messages.endShown(.otherAction)
      #expect(third.state.forgetting?.name == "Kept", "asked first")
      third.hand.settle(0.4)
      third.hand.controller.forget()
      #expect(third.hand.wait { third.state.recents.isEmpty })
      #expect(try third.documents.isEmpty && third.state.forgetting == nil)
    }
  }

  @Test("Where the file of a recent document is gone, the window that was open says so and no other stays")
  func missingBehindAnother() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      first.waitUntilKept()
      #expect(first.quit())
      try FileManager.default.removeItem(at: shelf.files.agreement)

      let second = shelf.sit()
      // The app shows windows by itself here, and nobody should see them.
      var made: [Hand] = []
      second.windows.onMake = { made.append(Hand($0)) }
      defer {
        second.windows.onMake = nil
        for hand in made { hand.close() }
      }
      #expect(second.hand.open(shelf.files.form))
      let id = try #require(second.state.recents.first { $0.name == "Rental agreement" }?.id)
      second.hand.controller.onOpenRecent(id, second.hand.controller)
      #expect(second.hand.wait { second.state.shown != nil || made.last?.controller.state.shown != nil })
      #expect(second.windows.all.count == 1)
      #expect(second.state.shown?.title == "“Rental agreement” can’t be found.")
      #expect(second.hand.press("Forget the work…"))
      #expect(second.state.forgetting?.name == "Rental agreement")
      second.hand.settle(0.5)
      #expect(second.hand.press("Forget"))
      #expect(second.hand.wait { !second.state.recents.contains { $0.name == "Rental agreement" } })
      #expect(second.model.name == "New patient", "the open document isn't the one that was meant")
    }
  }

  @Test("A document opens again where the person was reading")
  func samePlace() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(12), named: "Report.pdf")
      let first = shelf.sit()
      #expect(first.hand.open(file))
      let sheet = first.hand.desk.currentLayout.sheets[7].frame
      first.hand.scroll(sheet.minY + 200)
      first.hand.settle(0.3)
      let (page, place) = (first.model.currentPage, first.hand.desk.scrolledTo.y)
      #expect(page == first.model.packet.pages[7].id)
      #expect(first.quit())

      let second = shelf.sit()
      #expect(second.hand.open(file))
      #expect(second.model.currentPage == page && second.model.currentPage != nil)
      #expect(abs(second.hand.desk.scrolledTo.y - place) < 2)
      #expect(!second.model.hasWork, "reading isn't work")
    }
  }

  @Test("A locked PDF asks for its password each time, and shows nothing of itself before that")
  func lockedRecent() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(
        Papers.locked(Papers.form(), password: "sesame"), named: "Locked.pdf")
      @MainActor func unlock(_ sitting: Sitting) {
        let state = sitting.state
        #expect(
          sitting.hand.wait {
            if case .locked(_, isWrong: false, isOpening: false) = state.phase { true } else { false }
          })
        sitting.hand.settle(0.4)
        sitting.hand.type("sesame")
        sitting.hand.press(.enter)
        #expect(sitting.hand.wait { sitting.hand.controller.model != nil })
      }
      let first = shelf.sit()
      first.hand.controller.open(file)
      unlock(first)
      let box = first.drawBox()
      first.hand.settle(1)
      #expect(first.quit())
      let second = shelf.sit()
      let recent = try #require(second.state.recents.first)
      #expect(recent.name == "Locked" && recent.image == nil)
      second.hand.controller.onOpenRecent(recent.id, second.hand.controller)
      unlock(second)
      #expect(second.hand.boxes() == [box])
    }
  }
}
