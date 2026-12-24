import AppKit
import DeskKit
import FormReading
import Foundation
import MarginCore
import MarginUI
import PDFKit
import PrivateStore
import Testing
import os

@testable import MarginApp

// Large and strange documents in the real window, measured. See `Stress` for how to run them.

extension WindowTests {
  @Test("Strange and broken files open, or say why not, and nothing hangs", .enabled(if: Stress.isAsked))
  func stressStrangeFiles() async throws {
    let small = !Stress.isFull
    var files: [(name: String, make: () -> Data)] = StrangeFiles.broken().map { item in (item.name, { item.data }) }
    files += [
      ("Scripts.pdf", StrangeFiles.scripts), ("Tiny pages.pdf", StrangeFiles.tiny),
      ("Mixed sizes and turns.pdf", StrangeFiles.mixed), ("Five metres.pdf", StrangeFiles.huge),
      (
        "1,000 links and contents 200 deep.pdf",
        { StrangeFiles.links(pages: 100, links: 1_000, entries: 1_000, depth: 200) }
      ),
      ("2,000 fields on 40 pages.pdf", { StrangeFiles.form(pages: 40, fields: small ? 200 : 2_000) }),
      ("10,000 comments on a page.pdf", { StrangeFiles.comments(pages: 1, each: small ? 1_000 : 10_000) }),
      ("50,000 comments.pdf", { StrangeFiles.comments(pages: 10, each: small ? 500 : 5_000) }),
    ]
    try await Desk.onRunLoop {
      for (name, make) in files {
        Self.tryOut(Stress.file(name, make), named: name)
      }
    }
  }

  /// Opens a file, goes through all of it, makes a copy and closes it again.
  @MainActor
  static func tryOut(_ file: URL, named name: String) {
    let before = Stress.megabytes()
    var said = ""
    let isLeft = Stress.closing { hand in
      var outcome: String?
      let opening = Stress.measure(hand, most: 120, { outcome = hand.tryOpen(file, most: 120) }, until: { true })
      if let outcome {
        said = "\(outcome) after \(Stress.ms(opening.time)), held \(Stress.ms(opening.held))"
      } else {
        said = "opened in \(Stress.ms(opening.time)) (held \(Stress.ms(opening.held))); \(goThrough(hand))"
      }
    }
    Stress.note(
      name,
      said + "; after closing \(Stress.megabytes() - before) MB more than before"
        + (isLeft ? ", and the document is still in memory" : ""))
  }

  /// Waits for the first page, glides to the end, and makes a copy of all of it.
  @MainActor
  static func goThrough(_ hand: Hand) -> String {
    let model = hand.model
    let before = Stress.megabytes()
    let sharp = Stress.measure(hand, most: 60, {}, until: { hand.desk.isSharp })
    let frames = Stress.glide(hand, by: 900, frames: 600) { model.currentPage == model.packet.pages.last?.id }
    let afterGlide = Stress.megabytes()
    let sending = Stress.measure(
      hand, most: 300, { model.send(aim: .save) }, until: { model.sheet != .lastLook(.working) })
    let copy =
      switch model.sheet {
      case .lastLook(.ready): "ready"
      case .lastLook(.attention(_, let message, _)): "attention: \(message)"
      case .lastLook(.failed(let message, _, _)): "failed: \(message)"
      default: sending.isDone ? String(describing: model.sheet) : "still working"
      }
    model.leaveSheet()
    return "\(model.packet.pages.count) pages, sharp in \(sharp.isDone ? Stress.ms(sharp.time) : "never"); "
      + "gliding \(frames), \(afterGlide - before) MB more; copy \(copy) in \(Stress.ms(sending.time)) "
      + "(held \(Stress.ms(sending.held)))"
  }

  @Test(
    "A long document of text, through all that a person does with it", .enabled(if: Stress.isAsked),
    arguments: Stress.pages ?? (Stress.isFull ? [500, 1_000, 5_000] : [60, 240]))
  func stressLongText(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let name = "\(pages.formatted()) pages of text"
      let clock = ContinuousClock()
      let reading = clock.measure { _ = try? SourceFile(opening: file) }
      Stress.note(name, "reading the file alone takes \(Stress.ms(Stress.milliseconds(reading)))")
      let base = Stress.megabytes()
      let isLeft = Stress.closing { hand in
        var outcome: String?
        let opening = Stress.measure(hand, { outcome = hand.tryOpen(file) }, until: { true })
        if let outcome { return Stress.note(name, "\(outcome) after \(Stress.ms(opening.time))") }
        let sharp = Stress.measure(hand, most: 60, {}, until: { hand.desk.isSharp })
        Stress.note(
          name,
          "open in \(Stress.ms(opening.time)), first page sharp \(Stress.ms(sharp.time)) later; held at most "
            + "\(Stress.ms(max(opening.held, sharp.held))); \(Stress.megabytes() - base) MB")
        Self.measureMost(hand, name: name, base: base)
      }
      Stress.note(
        name,
        "after closing \(Stress.megabytes() - base) MB more than before"
          + (isLeft ? ", the document is still in memory" : ""))
    }
  }

  @MainActor
  static func measureMost(_ hand: Hand, name: String, base: Int) {
    let model = hand.model
    let pages = model.packet.pages
    // Gliding to the end and back.
    let down = Stress.glide(hand, by: 900, frames: 20_000) { model.currentPage == pages.last?.id }
    let atEnd = Stress.megabytes() - base
    let up = Stress.glide(hand, by: -900, frames: 20_000) { model.currentPage == pages.first?.id }
    Stress.note(name, "gliding to the end \(down), \(atEnd) MB there; back \(up), \(Stress.megabytes() - base) MB")
    let pictures = Stress.measure(hand, most: 600, {}, until: { hand.desk.finishPictures() })
    Stress.note(name, "all small pages drawn \(Stress.ms(pictures.time)) later, \(Stress.megabytes() - base) MB")

    // Finding a word on every page.
    let search = Stress.measure(
      hand, most: 300,
      {
        model.setFind(FindState(isOpen: true))
        model.setFind(FindState(isOpen: true, text: "premises"))
      },
      until: { if case .found = model.find.result { true } else { model.find.result == .nothing } })
    Stress.note(
      name,
      "finding a word: \(model.foundPlaces.count) places in \(Stress.ms(search.time)), held \(Stress.ms(search.held))")
    model.setFind(FindState())
    hand.settle(0.2)

    // Finding what is private.
    let hiding = Stress.measure(
      hand, most: 600, { model.beginHiding() }, until: { model.hiding?.progress == nil })
    Stress.note(
      name,
      "Find private: \(model.hiding?.found.count ?? 0) places in \(Stress.ms(hiding.time)), held \(Stress.ms(hiding.held))"
        + (hiding.isDone ? "" : ", not done"))
    // Blacking all of them out at once, and undoing that.
    let hidingAll = Stress.measure(
      hand, most: 600, { model.hideWhatWasFound() },
      until: {
        hand.settle(0.3); return true
      })
    let black = model.packet.pages.reduce(0) { $0 + $1.blackoutCount }
    let uncovering = Stress.measure(
      hand, most: 600, { model.undo() }, until: { model.packet.pages.allSatisfy { $0.blackoutCount == 0 } })
    Stress.note(
      name,
      "blacking out all \(black) at once \(Stress.ms(hidingAll.time)) (held \(Stress.ms(hidingAll.held))), undoing that "
        + "\(Stress.ms(uncovering.time)) (held \(Stress.ms(uncovering.held)))")
    model.endHiding()
    hand.settle(0.2)

    // Picking all pages for a new PDF.
    let grid = Stress.measure(
      hand, { model.press(ToolbarPlace.pickPages) },
      until: {
        hand.settle(0.5); return true
      })
    let all = Stress.measure(
      hand, { model.pickAll() },
      until: {
        hand.settle(0.5); return true
      })
    Stress.note(
      name,
      "Pick pages opens in \(Stress.ms(grid.time)) (held \(Stress.ms(grid.held))), all are picked in "
        + "\(Stress.ms(all.time)) (held \(Stress.ms(all.held)))")
    model.leaveGrid()
    hand.settle(0.3)

    // A copy of a part, then a black area far down and the copies with it.
    let part = Array(pages.suffix(20).map(\.id))
    let partCopy = copy(hand, only: part)
    Stress.note(name, "a copy of 20 pages: \(partCopy)")
    let deep = pages[min(3_999, pages.count - 15)]
    let covering = Stress.measure(
      hand,
      {
        model.add(.blackout(CGRect(x: 66, y: 690, width: 150, height: 40), text: "Part"), to: deep.id)
      }, until: { true })
    Stress.note(
      name,
      "blacking out on page \((pages.firstIndex { $0.id == deep.id } ?? 0) + 1) takes \(Stress.ms(covering.time)), held "
        + "\(Stress.ms(covering.held))")
    Stress.note(name, "a copy of all with it: \(copy(hand, only: nil))")
    Stress.note(name, "a copy of the last 20 pages with it: \(copy(hand, only: part))")
    let most = Array(pages.suffix(Limits.blackoutPages).map(\.id))
    Stress.note(name, "a copy of the last \(most.count) pages with it: \(copy(hand, only: most, most: 1_200))")
    model.undo()
    hand.settle(0.2)
    Stress.note(name, "a copy of all without it: \(copy(hand, only: nil))")

    // Moving a box on the last page with the pointer, as `desk-check measure` does.
    let last = pages.count - 1
    model.desk?.reveal(pages[last].id, nil, isGentle: false)
    hand.waitUntilSharp()
    model.choose(nil)
    model.add(.box(CGRect(x: 100, y: 300, width: 200, height: 120)), to: pages[last].id)
    hand.mouse(.leftMouseDown, hand.onPage(last, 100, 450))
    var steps: [Double] = []
    for step in 0..<100 {
      let start = ContinuousClock.now
      autoreleasepool {
        hand.mouse(.leftMouseDragged, hand.onPage(last, 100 + Double(step), 450))
        for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
        hand.window.contentView?.layoutSubtreeIfNeeded()
        CATransaction.flush()
      }
      steps.append(Stress.milliseconds(ContinuousClock.now - start))
    }
    hand.mouse(.leftMouseUp, hand.onPage(last, 200, 450))
    Stress.note(name, "moving a box on the last page: \(Stress.Frames(steps))")
    model.undo()
    model.undo()
    hand.settle(0.3)

    // Deleting all but ten pages, and undoing that.
    let deleting = Stress.measure(hand, { model.delete(pages: pages.dropFirst(10).map(\.id)) }, until: { true })
    hand.settle(0.3)
    let undoing = Stress.measure(hand, { model.undo() }, until: { model.packet.pages.count == pages.count })
    Stress.note(
      name,
      "deleting all but 10 pages \(Stress.ms(deleting.time)) (held \(Stress.ms(deleting.held))), undo "
        + "\(Stress.ms(undoing.time)) (held \(Stress.ms(undoing.held)))"
        + (undoing.isDone ? "" : ", and they aren't back"))
    hand.settle(0.3)

    // A remark on each page, up to three thousand, in the margin.
    let remarks = Stress.measure(
      hand,
      {
        _ = model.change { packet in
          for page in pages.prefix(3_000) {
            try packet.add(
              .remark("Ask about this", beside: CGRect(x: 500, y: 600, width: 30, height: 14)), to: page.id)
          }
        }
      },
      until: {
        hand.settle(0.3); return true
      })
    if !model.marginIsOpen { model.switchMargin() }
    hand.settle(0.5)
    let gliding = Stress.glide(hand, by: 900, frames: 200)
    var changes: [Double] = []
    for _ in 0..<10 {
      let start = ContinuousClock.now
      hand.desk.handChanged()
      changes.append(Stress.milliseconds(ContinuousClock.now - start))
    }
    Stress.note(
      name,
      "\(min(pages.count, 3_000)) remarks added at once in \(Stress.ms(remarks.time)) (held \(Stress.ms(remarks.held))); with the margin open, gliding \(gliding); "
        + "each change in hand \(Stress.ms(changes.sorted()[5]))")
  }

  /// Makes a copy and says what came of it, and how long it took.
  @MainActor
  static func copy(_ hand: Hand, only pages: [Page.ID]?, most: Double = 600) -> String {
    let model = hand.model
    var progress: LookProgress?
    let sending = Stress.measure(
      hand, most: most, { model.send(aim: .save, only: pages) },
      until: {
        progress = model.lookProgress ?? progress
        return model.sheet != .lastLook(.working)
      })
    let result =
      switch model.sheet {
      case .lastLook(.ready): "ready"
      case .lastLook(.attention(_, let message, _)): "attention: \(message)"
      case .lastLook(.failed(let message, _, _)): "failed: \(message)"
      default:
        sending.isDone
          ? String(describing: model.sheet)
          : "still working on page \(progress?.page ?? 0) of \(progress?.count ?? 0)"
            + (progress?.step == .reading ? ", reading it back," : "")
      }
    model.leaveSheet()
    hand.settle(0.2)
    return "\(result) in \(Stress.ms(sending.time)), held \(Stress.ms(sending.held))"
  }
}

extension WindowTests {
  /// Handwriting, boxes, notes and highlights, the way a thorough reader leaves them, at `place` on a page.
  static func someMark(_ number: Int) -> Mark {
    let (x, y) = (20 + CGFloat(number % 50) * 11, 20 + CGFloat(number / 50 % 70) * 10.5)
    let area = CGRect(x: x, y: y, width: 9, height: 8)
    switch number % 4 {
    case 0: return .pen((0..<12).map { CGPoint(x: x + CGFloat($0) * 0.8, y: y + 4 * sin(CGFloat($0))) })
    case 1: return .box(area)
    case 2: return Mark(.text(TextNote("ok", topLeft: area.origin, width: 30)))
    default: return .highlighter([area.origin, CGPoint(x: area.maxX, y: area.minY)])
    }
  }

  @Test(
    "Marks by the thousand: on one page and in a document, kept, brought back and undone", .enabled(if: Stress.isAsked))
  func stressMarks() async throws {
    let pages = Stress.isFull ? 100 : 10
    let onOne = Stress.isFull ? Limits.marksPerPage : 500
    let each = Stress.isFull ? 500 : 50
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let name = "\(onOne.formatted()) marks on one page and \(each) on each of the others"
      // One more than a page may have is refused, and says so.
      var packet = Packet(try SourceFile(opening: file))
      let first = packet.pages[0].id
      let clock = ContinuousClock()
      let adding = try clock.measure {
        for number in 0..<onOne { try packet.add(Self.someMark(number), to: first) }
        for page in packet.pages.dropFirst() {
          for number in 0..<each { try packet.add(Self.someMark(number), to: page.id) }
        }
      }
      var refused: (any Error)?
      do { try packet.add(Self.someMark(0), to: first) } catch { refused = error }
      let count = packet.pages.reduce(0) { $0 + $1.marks.count }
      Stress.note(
        name,
        "\(count.formatted()) marks put on the pages in the core in \(Stress.ms(Stress.milliseconds(adding))); one more on "
          + "the first page: \(refused?.localizedDescription ?? "taken")")

      // Kept as the app keeps it, and opened again.
      let place = StorePlace(in: Stress.folder.appending(path: "Store \(UUID().uuidString)"))
      defer { try? FileManager.default.removeItem(at: place.folder.deletingLastPathComponent()) }
      let sitting = Sitting(at: place)
      var kept: Duration?
      let work = packet.savedWork
      let digest = packet.sources[0].digest
      Task {
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        let open = try await sitting.keeper.work.begin(opened)
        open.update(WorkState(document: digest, work: work))
        let start = clock.now
        try await open.close()
        kept = clock.now - start
      }
      sitting.hand.wait(300) { kept != nil }
      sitting.quit()
      Stress.note(
        name,
        "keeping all of it, away from the main thread, \(kept.map { Stress.ms(Stress.milliseconds($0)) } ?? "never")")

      let again = Sitting(at: place)
      defer { again.quit() }
      let hand = again.hand
      let base = Stress.megabytes()
      let opening = Stress.measure(
        hand, most: 300, { hand.controller.open(file, asks: false) }, until: { hand.hasSharpDesk })
      let model = hand.model
      Stress.note(
        name,
        "opening it with its work, to a sharp first page: \(Stress.ms(opening.time)), held \(Stress.ms(opening.held)); "
          + "\(model.packet.pages.reduce(0) { $0 + $1.marks.count }.formatted()) marks came back, \(Stress.megabytes() - base) MB"
      )
      var collecting: [Double] = []
      for _ in 0..<5 {
        let start = clock.now
        _ = model.contentToKeep
        collecting.append(Stress.milliseconds(clock.now - start))
      }
      let down = Stress.glide(hand, by: 300, frames: 400) { model.currentPage == model.packet.pages.last?.id }
      Stress.note(
        name,
        "collecting what is kept \(Stress.ms(collecting.sorted()[2])) of the main thread; gliding through it \(down)")

      // Moving one mark on the full page, deleting all of them and undoing that.
      model.desk?.reveal(model.packet.pages[0].id, nil, isGentle: false)
      hand.waitUntilSharp()
      model.choose(nil)
      let box = Mark.box(CGRect(x: 200, y: 300, width: 120, height: 80))
      if model.packet.pages[0].marks.count < Limits.marksPerPage {
        model.add(box, to: model.packet.pages[0].id)
      }
      let ids = model.packet.pages[0].marks.map(\.id)
      let deleting = Stress.measure(
        hand,
        {
          model.selectedMarks = Set(ids)
          model.deleteSelected()
        }, until: { model.packet.pages[0].marks.isEmpty })
      let undoing = Stress.measure(hand, { model.undo() }, until: { model.packet.pages[0].marks.count == ids.count })
      Stress.note(
        name,
        "deleting the \(ids.count.formatted()) marks of the first page \(Stress.ms(deleting.time)) (held "
          + "\(Stress.ms(deleting.held))), undo \(Stress.ms(undoing.time)) (held \(Stress.ms(undoing.held)))"
          + (undoing.isDone ? "" : ", and they aren't back"))
      hand.settle(1)
    }
  }
}

extension Hand {
  /// Whether there is a document whose first page is sharp.
  @MainActor
  var hasSharpDesk: Bool { controller.desk?.isSharp == true }
}

extension WindowTests {
  @Test("Three hundred scanned pages of a megabyte each", .enabled(if: Stress.isAsked))
  func stressScans() async throws {
    let pages = Stress.isFull ? 300 : 12
    let file = Stress.file("Scans \(pages).pdf") { StrangeFiles.scans(pages, bytes: 1_000_000) }
    let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
    try await Desk.onRunLoop {
      let name = "\(pages) scanned pages, \(size / 1_000_000) MB"
      let base = Stress.megabytes()
      let isLeft = Stress.closing { hand in
        var outcome: String?
        let opening = Stress.measure(hand, { outcome = hand.tryOpen(file) }, until: { true })
        if let outcome { return Stress.note(name, "\(outcome) after \(Stress.ms(opening.time))") }
        let model = hand.model
        let sharp = Stress.measure(hand, most: 60, {}, until: { hand.desk.isSharp })
        Stress.note(
          name,
          "open in \(Stress.ms(opening.time)), sharp \(Stress.ms(sharp.time)) later, held at most "
            + "\(Stress.ms(max(opening.held, sharp.held))); \(Stress.megabytes() - base) MB")
        let down = Stress.glide(hand, by: 900, frames: 5_000) { model.currentPage == model.packet.pages.last?.id }
        let atEnd = Stress.megabytes() - base
        let up = Stress.glide(hand, by: -900, frames: 5_000) { model.currentPage == model.packet.pages.first?.id }
        Stress.note(name, "gliding to the end \(down), \(atEnd) MB there; back \(up), \(Stress.megabytes() - base) MB")
        let pictures = Stress.measure(hand, most: 600, {}, until: { hand.desk.finishPictures() })
        Stress.note(name, "all small pages drawn \(Stress.ms(pictures.time)) later, \(Stress.megabytes() - base) MB")
        // Finding a word means reading every page first.
        var firstFound: Double?
        let search = Stress.measure(
          hand, most: Stress.isFull ? 300 : 120,
          {
            model.setFind(FindState(isOpen: true))
            model.setFind(FindState(isOpen: true, text: "premises"))
          },
          until: {
            if firstFound == nil, !model.foundPlaces.isEmpty { firstFound = 0 }
            return model.find.progress == nil && model.find.result != .looking
          })
        Stress.note(
          name,
          "finding a word: \(model.foundPlaces.count) places, "
            + (search.isDone ? "all read in" : "still reading after")
            + " \(Stress.ms(search.time)) (\(Int((model.find.progress ?? 1) * 100))%), held \(Stress.ms(search.held)); "
            + "\(Stress.megabytes() - base) MB")
        model.setFind(FindState())
        hand.settle(0.3)
        Stress.note(
          name, "a copy of the first 20 pages: \(Self.copy(hand, only: model.packet.pages.prefix(20).map(\.id)))")
        Stress.note(name, "a copy of all: \(Self.copy(hand, only: nil))")
      }
      Stress.note(
        name,
        "after closing \(Stress.megabytes() - base) MB more than before"
          + (isLeft ? ", the document is still in memory" : ""))
    }
  }

  @Test("A form of forty pages and two thousand fields", .enabled(if: Stress.isAsked))
  func stressForm() async throws {
    let fields = Stress.isFull ? 2_000 : 200
    let file = Stress.file("Form of \(fields) fields.pdf") { StrangeFiles.form(pages: 40, fields: fields) }
    try await Desk.onRunLoop {
      let name = "A form of 40 pages and \(fields.formatted()) fields"
      _ = Stress.closing(readsForms: true) { hand in
        guard hand.tryOpen(file) == nil else { return }
        let model = hand.model
        // Until every page is read. That it is still looking only shows after a moment, so that alone says nothing.
        let finding = Stress.measure(
          hand, most: 300, { model.choose(.fill) },
          until: { model.lookedThrough.isEmpty && !model.looksForBlanks })
        Stress.note(
          name,
          "Fill finds \(model.allBlanks.count) blanks in \(Stress.ms(finding.time)), held \(Stress.ms(finding.held))")
        guard let last = model.allBlanks.last?.place else { return Stress.note(name, "no blanks to fill") }
        let filling = Stress.measure(
          hand, most: 300, { model.goToBlank(last) },
          until: {
            hand.settle(0.3); return true
          })
        hand.settle(1)
        var typing: [Double] = []
        for letter in "Nora Ellis" {
          let start = ContinuousClock.now
          hand.type(String(letter))
          typing.append(Stress.milliseconds(ContinuousClock.now - start))
        }
        Stress.note(
          name,
          "going to the last blank \(Stress.ms(filling.time)) (held \(Stress.ms(filling.held))); typing a letter there "
            + "\(Stress.ms(typing.sorted()[typing.count / 2])), at most \(Stress.ms(typing.max() ?? 0))")
        Stress.note(name, "a copy of all: \(Self.copy(hand, only: nil))")
      }
    }
  }
}

extension WindowTests {
  @Test(
    "A tenant and a landlord who sign on each page of a long document", .enabled(if: Stress.isAsked),
    arguments: Stress.pages ?? (Stress.isFull ? [1_000, 5_000] : [240]))
  func stressSigners(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let name = "\(pages.formatted()) pages that two people sign"
      let hand = Hand(engines: .samples(hasSignature: true))
      defer { hand.close() }
      guard hand.tryOpen(file) == nil else { return Stress.note(name, "it didn't open") }
      let model = hand.model
      #expect(hand.wait(600) { model.lookedThrough.isEmpty })
      let desk = model.desk
      model.desk = nil
      model.blanksAreAsked = true
      for page in model.packet.pages {
        model.blanks[page.id] = ["Tenant", "Landlord"].enumerated().map { place, role in
          var line = FormBlank(
            id: role, kind: .signature, area: CGRect(x: 72 + 250 * CGFloat(place), y: 60, width: 200, height: 24),
            name: role)
          line.signer = Blank.Signer(role: role)
          return line
        }
      }
      let clock = ContinuousClock()
      let first = clock.measure { _ = model.signers }
      let again = clock.measure { for _ in 0..<1_000 { _ = model.signers } }
      #expect(model.signers.waiting.count == pages * 2 && model.signers.everybody == ["Tenant", "Landlord"])
      Stress.note(
        name,
        "whose line is whose takes \(Stress.ms(Stress.milliseconds(first))), and 1,000 more questions "
          + "\(Stress.ms(Stress.milliseconds(again)))")
      model.desk = desk
      model.desk?.handChanged()
      hand.settle(1)
      // Before the first signature, with it, after it is taken back, and something that has nothing to do with it.
      let id = model.packet.pages[0].id
      let steps: [(String, () -> Void)] = [
        ("the first signature", { model.sign(.blank(BlankPlace(page: id, blank: "Tenant"))) }),
        ("taking it back", { model.undo() }),
        ("a box on the page", { model.add(.box(CGRect(x: 100, y: 300, width: 80, height: 40)), to: id) }),
        ("a text begins", { model.beginText(at: CGPoint(x: 100, y: 500), on: model.packet.pages[0]) }),
        ("a letter in it", { model.type("T") }), ("another one", { model.type("Th") }),
        ("the end of it", { model.endTyping() }),
        (
          "moving everything",
          { model.move(model.packet.pages[0].marks.map(\.id), by: CGSize(width: 5, height: 5), during: .init()) }
        ),
      ]
      let clockAfter = clock.measure {
        model.keptSigners = nil; _ = model.signers
      }
      Stress.note(name, "asked again from the beginning \(Stress.ms(Stress.milliseconds(clockAfter)))")
      let times = steps.map { what, step in "\(what) \(Stress.ms(Stress.step(hand, step)))" }
      Stress.note(name, "holds the main thread for: " + times.joined(separator: ", "))
    }
  }

  @Test("The most a copy with something blacked out may have, and one page more", .enabled(if: Stress.isAsked))
  func stressBlackoutLimit() async throws {
    let pages = Stress.isFull ? Limits.blackoutPages : 12
    let file = Stress.file("Text \(pages + 1).pdf") { StrangeFiles.text(pages + 1) }
    var packet = Packet(try SourceFile(opening: file))
    try packet.add(.blackout(CGRect(x: 66, y: 690, width: 150, height: 40), text: "Part"), to: packet.pages[0].id)
    let name = "A copy with a black area"
    Stress.note(
      name,
      "of \(pages + 1) pages: \(Export.problem(with: packet.pages)?.localizedDescription ?? "nothing is said beforehand")"
    )
    let chosen = Array(packet.pages.prefix(pages))
    let peak = OSAllocatedUnfairLock(initialState: 0)
    let isDone = OSAllocatedUnfairLock(initialState: false)
    Thread.detachNewThread {
      while !isDone.withLock({ $0 }) {
        let now = Stress.megabytesWithoutRelief()
        peak.withLock { $0 = max($0, now) }
        usleep(100_000)
      }
    }
    let base = Stress.megabytes()
    let clock = ContinuousClock()
    let start = clock.now
    var outcome = ""
    do {
      let copy = try await Task.detached { [packet] in
        try CheckedCopy.make(of: chosen, hidden: Hidden(in: packet), reader: NoWords())
      }.value
      outcome = "made and checked, \(copy.report.bytes / 1_000_000) MB"
    } catch {
      outcome = "failed: \(error.localizedDescription)"
    }
    isDone.withLock { $0 = true }
    Stress.note(
      name,
      "of \(pages) pages: \(outcome) in \(Stress.ms(Stress.milliseconds(clock.now - start))), at most "
        + "\(peak.withLock { $0 } - base) MB more than before")
  }

  @Test("Many windows, the same file twice, and a file that changes while it is open", .enabled(if: Stress.isAsked))
  func stressWindows() async throws {
    let pages = Stress.isFull ? 1_000 : 30
    let files = (0..<8).map { number in
      Stress.file("Window \(number + 1), \(pages + number) pages.pdf") { StrangeFiles.text(pages + number) }
    }
    try await Desk.onRunLoop {
      let place = StorePlace(in: Stress.folder.appending(path: "Store \(UUID().uuidString)"))
      defer { try? FileManager.default.removeItem(at: place.folder.deletingLastPathComponent()) }
      let sitting = Sitting(at: place)
      defer { sitting.quit() }
      let windows = sitting.windows
      let base = Stress.megabytes()
      let opening = Stress.measure(
        sitting.hand, most: 600, { windows.open(files, asks: false) },
        until: { files.allSatisfy { file in windows.all.contains { $0.shows(file) && $0.model != nil } } })
      sitting.hand.settle(2)
      Stress.note(
        "Eight windows of \(pages.formatted()) pages",
        "all open in \(Stress.ms(opening.time)), held \(Stress.ms(opening.held)); \(Stress.megabytes() - base) MB")
      let pictures = Stress.measure(
        sitting.hand, most: 900, {}, until: { windows.all.allSatisfy { $0.desk?.finishPictures() ?? true } })
      Stress.note(
        "Eight windows of \(pages.formatted()) pages",
        "all small pages drawn \(Stress.ms(pictures.time)) later; \(Stress.megabytes() - base) MB")

      // The same file again, and a copy of it under another name.
      let count = windows.all.count
      windows.open([files[0]], asks: false)
      sitting.hand.settle(1)
      let twin = Stress.folder.appending(path: "Documents/Twin of window 1.pdf")
      try? FileManager.default.removeItem(at: twin)
      try FileManager.default.copyItem(at: files[0], to: twin)
      defer { try? FileManager.default.removeItem(at: twin) }
      windows.open([twin], asks: false)
      sitting.hand.wait(60) { windows.all.contains { $0.shows(twin) && ($0.model != nil || $0.failure != nil) } }
      let twinWindow = windows.all.first { $0.shows(twin) }
      Stress.note(
        "The same file twice",
        "opening it again leaves \(windows.all.count - count) more windows; a copy of it under another name "
          + (twinWindow?.model != nil
            ? "opens in a window of its own"
            : twinWindow?.failure.map { "is refused: \($0.why.localizedDescription)" } ?? "does nothing"))

      for controller in windows.all where !controller.shows(files[0]) { controller.window?.close() }
      sitting.hand.settle(2)
      Stress.note("Eight windows of \(pages.formatted()) pages", "after closing seven, \(Stress.megabytes() - base) MB")

      // The file is written over and then emptied while it is open. What was opened stays.
      let changed = files[0]
      let before = try Data(contentsOf: changed)
      defer { try? before.write(to: changed) }
      let hand = sitting.hand
      guard let model = windows.all.first(where: { $0.shows(changed) })?.model else { return }
      try StrangeFiles.text(3).write(to: changed)
      hand.settle(1)
      let down = Stress.glide(hand, by: 900, frames: 300)
      try Data().write(to: changed)
      hand.settle(1)
      let search = Stress.measure(
        hand, most: 300,
        {
          model.setFind(FindState(isOpen: true))
          model.setFind(FindState(isOpen: true, text: "Part 25"))
        }, until: { if case .found = model.find.result { true } else { model.find.result == .nothing } })
      model.setFind(FindState())
      let part = Self.copy(hand, only: model.packet.pages.prefix(30).map(\.id))
      Stress.note(
        "A file that changes while it is open",
        "\(model.packet.pages.count) pages stay; gliding \(down); finding \(model.find.result == .nothing ? "nothing" : "it") "
          + "in \(Stress.ms(search.time)); a copy of 30 pages: \(part); messages: "
          + (windows.all.first { $0.shows(changed) }?.state.messages.all.map(\.message.title).joined(separator: " / ")
            ?? ""))
    }
  }

  @Test("A full disk while a large document is being kept", .enabled(if: Stress.isAsked))
  func stressFullDisk() async throws {
    let pages = Stress.isFull ? 1_000 : 30
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let isFull = OSAllocatedUnfairLock(initialState: false)
      var place = StorePlace(in: Stress.folder.appending(path: "Store \(UUID().uuidString)"))
      defer { try? FileManager.default.removeItem(at: place.folder.deletingLastPathComponent()) }
      place.makeFull { isFull.withLock { $0 } }
      let name = "A full disk while \(pages.formatted()) pages are kept"
      do {
        let sitting = Sitting(at: place)
        let hand = sitting.hand
        guard hand.open(file) else { return }
        let model = hand.model
        for page in model.packet.pages.prefix(200) { model.add(Self.someMark(1), to: page.id) }
        hand.wait(30) { model.saver.standing == .kept }
        isFull.withLock { $0 = true }
        for page in model.packet.pages.prefix(200) { model.add(Self.someMark(2), to: page.id) }
        hand.wait(30) { model.saver.standing == .failed }
        let said = hand.controller.state.messages.all.map(\.message.title).joined(separator: " / ")
        isFull.withLock { $0 = false }
        model.add(Self.someMark(3), to: model.packet.pages[0].id)
        let again = hand.wait(60) { model.saver.standing == .kept }
        Stress.note(
          name,
          "while it is full the bar says \(model.saver.standing == .failed ? "not saved" : "\(model.saver.standing)") "
            + "and the window says “\(said)”; once there is room it is \(again ? "kept again by itself" : "still not kept")"
        )
        sitting.quit()
      }
      let later = Sitting(at: place)
      defer { later.quit() }
      guard later.hand.open(file) else { return }
      let marks = later.hand.model.packet.pages.reduce(0) { $0 + $1.marks.count }
      Stress.note(name, "opened again: \(marks) of 401 marks are there")
    }
  }
}

/// Reads no words, so that only drawing and checking the copy is measured.
struct NoWords: WordReader {
  func words(in picture: FinishedPicture) throws -> [FoundWord] { [] }
}

extension WindowTests {
  @Test(
    "Opening, going through and closing the same long document again and again leaves nothing behind",
    .enabled(if: Stress.isAsked))
  func stressReopening() async throws {
    let pages = Stress.isFull ? 1_000 : 60
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let base = Stress.megabytes()
      var after: [String] = []
      for _ in 0..<4 {
        let isLeft = Stress.closing { hand in
          guard hand.tryOpen(file) == nil else { return }
          let model = hand.model
          _ = Stress.glide(hand, by: 1_800, frames: 3_000) { model.currentPage == model.packet.pages.last?.id }
          hand.wait(120) { hand.desk.finishPictures() }
        }
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        after.append("\(Stress.megabytes() - base) MB" + (isLeft ? " (still in memory)" : ""))
      }
      Stress.note(
        "\(pages.formatted()) pages opened, gone through and closed four times",
        "after each: " + after.joined(separator: ", "))
    }
  }
}

extension WindowTests {
  @Test(
    "The small pages of a long document: what they take, and how they scroll", .enabled(if: Stress.isAsked),
    arguments: Stress.pages ?? (Stress.isFull ? [1_000, 5_000, 10_000] : [60]))
  func stressSmallPages(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let name = "Small pages, \(pages.formatted())"
      let base = Stress.megabytes()
      let strip = CGPoint(x: 66, y: 400)
      for round in 1...2 {
        let isLeft = Stress.closing { hand in
          guard hand.tryOpen(file) == nil else { return }
          let model = hand.model
          func memory() -> String { "\(Stress.megabytes() - base) MB" }
          let drawing = Stress.measure(hand, most: 600, {}, until: { hand.desk.finishPictures() })
          Stress.note(name, "at rest after \(Stress.ms(drawing.time)), held \(Stress.ms(drawing.held)): \(memory())")
          guard round == 1 else { return }
          let calm = Stress.glide(hand, by: 30, frames: 400, at: strip)
          let down = Stress.glide(hand, by: 900, frames: pages / 5, at: strip)
          let atEnd = memory()
          let back = Stress.glide(hand, by: -900, frames: pages / 5, at: strip)
          Stress.note(
            name, "the strip, 30 points a frame: \(calm); 900 a frame: \(down), \(atEnd); back \(back), \(memory())")
          // Ten thousand pages would take half an hour, and show nothing that five thousand don't.
          for isOpen in pages > 5_000 ? [] : [true, false] {
            if model.pagesAreOpen != isOpen { model.switchPages() }
            model.desk?.reveal(model.packet.pages[0].id, nil, isGentle: false)
            hand.settle(1)
            let down = Stress.glide(hand, by: 900, frames: pages * 2) {
              model.currentPage == model.packet.pages.last?.id
            }
            let up = Stress.glide(hand, by: -900, frames: pages * 2) {
              model.currentPage == model.packet.pages.first?.id
            }
            Stress.note(
              name,
              "gliding over the paper to the end, the strip \(isOpen ? "open" : "closed"): \(down); back: \(up), \(memory())"
            )
          }
          if !model.pagesAreOpen { model.switchPages() }
          hand.settle(0.5)
          model.toggleGrid()
          hand.settle(1)
          let opened = memory()
          let grid = Stress.glide(hand, by: -300, frames: 600)
          let after = memory()
          model.leaveGrid()
          hand.settle(1)
          Stress.note(name, "all pages at a glance: \(opened), gliding \(grid), \(after); closed again \(memory())")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        Stress.note(
          name,
          "after closing it \(round == 1 ? "once" : "twice"): \(Stress.megabytes() - base) MB more than before"
            + (isLeft ? ", the document is still in memory" : ""))
      }
    }
  }
}
