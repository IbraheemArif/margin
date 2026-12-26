import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// The five drawings again, but with the real window and real documents in it, and some states the
/// drawings don't show.
@MainActor
struct Pictures {
  let folder: URL
  let names: [String]
  let files: SampleFiles
  let snapshot: Snapshot

  init(folder: URL, names: [String]) throws {
    self.folder = folder
    self.names = names
    files = try SampleFiles()
    snapshot = try Snapshot()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  func draw() throws {
    defer { files.delete() }
    try draw("form", form)
    try draw("lease", lease)
    try draw("look", look)
    try draw("sign", sign)
    try draw("empty", empty)
    try draw("more-smallest", smallest)
    try draw("more-wide", wide)
    try draw("more-selected", selected)
    try draw("more-black-out", blackOut)
    try draw("more-find", find)
    try draw("more-message", message)
    try draw("more-question", question)
    try draw("more-changed", changed)
    try draw("more-missing", missing)
    try draw("more-problem", problem)
    try draw("more-not-kept", notKept)
    try draw("more-password", password)
    try draw("more-typing", typing)
    try draw("more-words-of-blanks", wordsOfBlanks)
    try draw("more-left-undone", leftUndone)
    try draw("more-flight", flight)
    try draw("more-settings", settings)
    try drawEveryday()
  }

  func draw(_ name: String, _ work: (String) throws -> Void) throws {
    guard names.isEmpty || names.contains(where: name.contains) else { return }
    try work(name)
  }

  /// The app on a store of its own, used by a made-up person who has told it her details.
  private func sit(
    at place: StorePlace? = nil, hasSignature: Bool = false, size: CGSize = Measure.openingWindow
  ) -> Sitting {
    let sitting = Sitting(
      at: place ?? StorePlace(in: files.folder.appending(path: UUID().uuidString)), size: size)
    sitting.app.person.set(Engines.nora)
    if hasSignature { sitting.app.person.add(Writing.signature.strokes) }
    return sitting
  }

  func take(_ name: String, _ hand: Hand) throws {
    let image = Snapshot.framed(try snapshot.picture(of: hand.window), hand.window)
    try Snapshot.write(image, to: folder.appending(path: name + ".png"))
    print(name)
  }

  // MARK: The drawings

  /// Three blanks filled, and the fourth half typed.
  private func form(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.form)
    hand.press(.tab)
    for value in ["Nora Ellis", "555-0104", "14 Alder Lane, Apartment 3"] {
      hand.type(value)
      hand.press(.tab)
    }
    hand.type("Port Ell")
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  /// The pointer on the printed words of a box, and on those of a line. Each lights its blank.
  private func wordsOfBlanks(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.form)
    hand.model.choose(.fill)
    hand.wait { !hand.desk.wordsAreMissing }
    hand.settle(0.5)
    for (part, place) in [("box", CGPoint(x: 487, y: 267)), ("line", CGPoint(x: 60, y: 135))] {
      hand.mouse(.mouseMoved, hand.onPage(0, place.x, place.y))
      hand.settle(0.3)
      try take("\(name)-\(part)", hand)
    }
    hand.close()
  }

  /// A date circled, an arrow to it with a few words, two areas blacked out, and a page of notes
  /// held back.
  func workedOn(_ hand: Hand) -> Hand {
    hand.open(files.agreement)
    hand.model.choose(nil)
    hand.type("d")
    hand.drag(
      Writing.roughCircle(in: CGRect(x: 172, y: 374, width: 160, height: 32)).map {
        hand.onPage(0, $0.x, $0.y)
      }, rest: 0.6)
    hand.drag(
      Writing.roughArrow(from: CGPoint(x: 434, y: 410), to: CGPoint(x: 343, y: 393)).map {
        hand.onPage(0, $0.x, $0.y)
      }, rest: 0.6)
    hand.type("t")
    var options = hand.model.options
    options.text.colour = .rust
    hand.model.setOptions(options)
    hand.click(hand.onPage(0, 442, 411))
    hand.type("Keys at 9?")
    hand.press(.escape)
    hand.type("b")
    // The foot of the page has to be in view for that.
    hand.scroll(200)
    hand.wait { !hand.desk.wordsAreMissing }
    hand.settle(0.3)
    hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
    hand.drag(from: hand.onPage(0, 238, 675), to: hand.onPage(0, 330, 675))
    hand.model.holdBack([hand.model.packet.pages[2].id])
    hand.scroll(-200)
    hand.settle(1)
    hand.type("d")
    return hand
  }

  private func lease(_ name: String) throws {
    let hand = workedOn(sit().hand)
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  private func sign(_ name: String) throws {
    let hand = workedOn(sit().hand)
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.model.sign(.blank(BlankPlace(page: hand.model.packet.pages[1].id, blank: "tenant")))
    hand.settle(0.6)
    hand.write()
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  private func look(_ name: String) throws {
    let hand = workedOn(sit(hasSignature: true).hand)
    hand.model.sign(.blank(BlankPlace(page: hand.model.packet.pages[1].id, blank: "tenant")))
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.settle(0.3)
    hand.click(CGPoint(x: 1374, y: 26))
    hand.wait(30) { hand.model.copyToSend != nil }
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  // MARK: More than the drawings show

  private func smallest(_ name: String) throws {
    let hand = sit(size: Measure.smallestWindow).hand
    hand.open(files.form)
    hand.press(.tab)
    hand.type("Nora Ellis")
    hand.press(.tab)
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  /// The paper is wider than the window, and goes under the margin.
  private func wide(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.pinch(by: 2.2, at: hand.onPage(0, 300, 420))
    hand.waitUntilSharp()
    try take(name, hand)
    hand.close()
  }

  private func selected(_ name: String) throws {
    let hand = workedOn(sit().hand)
    hand.model.choose(nil)
    hand.click(hand.onPage(0, 172, 390))
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  /// In the middle of a drag, before the button is let go.
  private func blackOut(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.type("b")
    hand.settle(0.4)
    hand.mouse(.leftMouseDown, hand.onPage(0, 183, 527))
    for step in 1...10 {
      hand.mouse(.leftMouseDragged, hand.onPage(0, 183, 527 + Double(step) * 2.6))
    }
    hand.settle(0.2)
    try take(name, hand)
    hand.mouse(.leftMouseUp, hand.onPage(0, 183, 553))
    hand.close()
  }

  private func find(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.command("f")
    hand.settle(0.5)
    hand.type("alder")
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  private func message(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.type("b")
    hand.settle(0.4)
    hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
    hand.settle(0.8)
    try take(name, hand)
    hand.close()
  }

  // MARK: What was kept

  /// The same blank form, for someone else.
  private func question(_ name: String) throws {
    let place = StorePlace(in: files.folder.appending(path: name))
    let first = sit(at: place)
    first.hand.open(files.form)
    first.hand.press(.tab)
    first.hand.type("Nora Ellis")
    first.quit()
    let copy = files.folder.appending(path: "New patient, Olive.pdf")
    try FileManager.default.copyItem(at: files.form, to: copy)
    let second = sit(at: place)
    second.hand.open(copy)
    second.hand.settle(0.8)
    try take(name, second.hand)
    second.quit()
  }

  private func changed(_ name: String) throws {
    let place = StorePlace(in: files.folder.appending(path: name))
    let file = try files.add(Papers.agreement(), named: "Agreement.pdf")
    let first = sit(at: place)
    first.hand.open(file)
    first.hand.model.add(
      .circle(CGRect(x: 172, y: 386, width: 160, height: 32)), to: first.hand.model.packet.pages[0].id)
    first.quit()
    try Papers.report(4).write(to: file)
    let second = sit(at: place)
    second.hand.open(file)
    second.hand.settle(0.8)
    try take(name, second.hand)
    second.hand.press("Continue")
    second.hand.settle(0.8)
    try take(name + "-after", second.hand)
    second.quit()
  }

  /// One of the recent documents, and its file is gone.
  private func missing(_ name: String) throws {
    let place = StorePlace(in: files.folder.appending(path: name))
    let first = sit(at: place)
    for paper in [Papers.invoice(), Papers.statement(), Papers.agreement()].enumerated() {
      let file = try files.add(paper.element, named: ["Invoice", "Statement", "Lease"][paper.offset] + ".pdf")
      let hand = first.window()
      hand.open(file)
      hand.settle(0.8)
      hand.close()
    }
    first.quit()
    try FileManager.default.removeItem(at: files.folder.appending(path: "Lease.pdf"))
    let second = sit(at: place)
    second.hand.settle(0.3)
    second.hand.press("Lease")
    second.hand.settle(0.8)
    try take(name, second.hand)
    second.hand.press("Forget the work…")
    second.hand.settle(0.8)
    try take(name + "-forget", second.hand)
    second.quit()
  }

  /// The key to the store is gone.
  private func problem(_ name: String) throws {
    let folder = files.folder.appending(path: name)
    let first = sit(at: StorePlace(in: folder, key: "the right one"))
    first.hand.open(files.form)
    first.quit()
    let second = sit(at: StorePlace(in: folder))
    second.hand.settle(0.8)
    try take(name, second.hand)
    second.hand.open(files.form)
    second.hand.settle(0.8)
    try take(name + "-open", second.hand)
    second.hand.close()
  }

  /// The disk is full.
  private func notKept(_ name: String) throws {
    var place = StorePlace(in: files.folder.appending(path: name))
    let sign = files.folder.appending(path: "full")
    place.makeFull { sign.isThere }
    let sitting = sit(at: place)
    sitting.hand.open(files.form)
    sitting.hand.settle(1.5)
    try Data().write(to: sign)
    sitting.hand.press(.tab)
    sitting.hand.type("Nora")
    sitting.hand.settle(1.6)
    try take(name, sitting.hand)
    try FileManager.default.removeItem(at: sign)
    sitting.quit()
  }

  // MARK: More

  private func password(_ name: String) throws {
    let file = try files.add(
      Papers.locked(Papers.statement(), password: "x"), named: "Statement, locked.pdf")
    let hand = sit().hand
    hand.controller.open(file)
    hand.settle(1)
    hand.type("wrong")
    hand.press(.enter)
    hand.settle(0.8)
    try take(name, hand)
    hand.close()
  }

  private func typing(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.type("t")
    hand.click(hand.onPage(0, 330, 170))
    hand.type("Ask about the cat flap, and who pays for it.")
    hand.press(.left, flags: [.option, .shift])
    hand.press(.left, flags: [.option, .shift])
    hand.settle(0.4)
    try take(name, hand)
    hand.close()
  }

  /// Page 1 on its way to where it stays.
  private func flight(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.model.holdBack([hand.model.packet.pages[0].id])
    hand.settle(0.17)
    try take(name, hand)
    hand.close()
  }

  private func settings(_ name: String) throws {
    let sitting = sit(hasSignature: true)
    sitting.hand.open(files.agreement)
    sitting.drawSomething()
    let other = sitting.window()
    other.open(files.statement)
    other.settle(1)
    let settings = SettingsWindow(
      engines: sitting.app.engines, person: sitting.app.person, windows: sitting.windows)
    let window = settings.make()
    window.alphaValue = 0
    window.orderFrontRegardless()
    Task { await settings.update() }
    for (section, ending) in [(SettingsSection.details, ""), (.kept, "-kept")] {
      settings.state.section = section
      let end = Date().addingTimeInterval(1)
      while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
      try Snapshot.write(
        Snapshot.framed(snapshot.picture(of: window), window),
        to: folder.appending(path: name + ending + ".png"))
      print(name + ending)
    }
    window.close()
    sitting.quit()
  }

  private func leftUndone(_ name: String) throws {
    let hand = sit().hand
    hand.open(files.agreement)
    hand.command("s")
    hand.wait(30) { hand.model.copyToSend != nil }
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  /// After quitting and opening the app again, so everything here comes from the store.
  private func empty(_ name: String) throws {
    let place = StorePlace(in: files.folder.appending(path: name))
    let first = sit(at: place)
    let invoice = first.window()
    invoice.open(files.invoice)
    invoice.command("s")
    invoice.wait(30) { invoice.model.copyToSend != nil }
    invoice.model.save(to: files.folder.appending(path: "Invoice copy.pdf"))
    invoice.settle(1)
    invoice.close()
    let statement = first.window()
    statement.open(files.statement)
    statement.type("b")
    statement.settle(0.3)
    statement.drag(from: statement.onPage(0, 75, 290), to: statement.onPage(0, 190, 290))
    statement.drag(from: statement.onPage(0, 225, 290), to: statement.onPage(0, 350, 290))
    statement.settle(1)
    statement.close()
    let agreement = workedOn(first.window())
    agreement.settle(1)
    agreement.close()
    first.quit()
    let second = sit(at: place)
    second.hand.settle(0.5)
    try take(name, second.hand)
    second.quit()
  }
}

extension Sitting {
  fileprivate func drawSomething() {
    hand.model.add(
      .circle(CGRect(x: 172, y: 386, width: 160, height: 32)), to: hand.model.packet.pages[0].id)
  }
}

extension URL {
  fileprivate var isThere: Bool { FileManager.default.fileExists(atPath: path) }
}
