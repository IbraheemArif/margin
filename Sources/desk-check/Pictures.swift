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
    try draw("more-password", password)
    try draw("more-typing", typing)
    try draw("more-left-undone", leftUndone)
    try draw("more-flight", flight)
    try draw("more-settings", settings)
  }

  private func draw(_ name: String, _ work: (String) throws -> Void) throws {
    guard names.isEmpty || names.contains(where: name.contains) else { return }
    try work(name)
  }

  private func take(_ name: String, _ hand: Hand) throws {
    let image = Snapshot.framed(try snapshot.picture(of: hand.window), hand.window)
    try Snapshot.write(image, to: folder.appending(path: name + ".png"))
    print(name)
  }

  // MARK: The drawings

  /// Three blanks filled, and the fourth half typed.
  private func form(_ name: String) throws {
    let hand = Hand(engines: .samples())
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

  /// A date circled, an arrow to it with a few words, two details blacked out, and a page of notes
  /// held back.
  private func workedOn(_ hand: Hand) -> Hand {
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
    hand.settle(0.3)
    hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
    hand.drag(from: hand.onPage(0, 238, 675), to: hand.onPage(0, 330, 675))
    hand.model.holdBack([hand.model.packet.pages[2].id])
    hand.settle(1)
    hand.type("d")
    return hand
  }

  private func lease(_ name: String) throws {
    let hand = workedOn(Hand(engines: .samples()))
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  private func sign(_ name: String) throws {
    let hand = workedOn(Hand(engines: .samples()))
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.model.sign(.blank(BlankPlace(page: hand.model.packet.pages[1].id, blank: "tenant")))
    hand.settle(0.6)
    // The pad is in the middle of the window, and its paper begins under the words.
    let corner = CGPoint(x: (1440 - 640) / 2, y: 900 / 2 - 194 + 97)
    for line in Writing.name() {
      hand.drag(line.map { CGPoint(x: corner.x + $0.x, y: corner.y + $0.y) })
    }
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  private func look(_ name: String) throws {
    let hand = workedOn(Hand(engines: .samples(hasSignature: true)))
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
    let hand = Hand(engines: .samples(), size: Measure.smallestWindow)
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
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.pinch(by: 2.2, at: hand.onPage(0, 300, 420))
    hand.waitUntilSharp()
    try take(name, hand)
    hand.close()
  }

  private func selected(_ name: String) throws {
    let hand = workedOn(Hand(engines: .samples()))
    hand.model.choose(nil)
    hand.click(hand.onPage(0, 172, 390))
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  /// In the middle of a drag, before the button is let go.
  private func blackOut(_ name: String) throws {
    let hand = Hand(engines: .samples())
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
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.command("f")
    hand.settle(0.5)
    hand.type("alder")
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  private func message(_ name: String) throws {
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.type("b")
    hand.settle(0.4)
    hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
    hand.settle(0.8)
    try take(name, hand)
    hand.close()
  }

  private func password(_ name: String) throws {
    let file = try files.add(
      Papers.locked(Papers.statement(), password: "x"), named: "Statement, locked.pdf")
    let hand = Hand(engines: .samples())
    hand.controller.open(file)
    hand.settle(1)
    hand.type("wrong")
    hand.press(.enter)
    hand.settle(0.8)
    try take(name, hand)
    hand.close()
  }

  private func typing(_ name: String) throws {
    let hand = Hand(engines: .samples())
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

  /// Page 1 on its way to the margin.
  private func flight(_ name: String) throws {
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.model.holdBack([hand.model.packet.pages[0].id])
    hand.settle(0.17)
    try take(name, hand)
    hand.close()
  }

  private func settings(_ name: String) throws {
    let engines = Engines.samples(hasSignature: true)
    let person = Person(engines.work)
    let settings = SettingsWindow(engines: engines, person: person) { _ in }
    let window = settings.make()
    window.alphaValue = 0
    window.orderFrontRegardless()
    Task { await person.load() }
    let end = Date().addingTimeInterval(1)
    while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    try Snapshot.write(
      Snapshot.framed(snapshot.picture(of: window), window),
      to: folder.appending(path: name + ".png"))
    print(name)
    window.close()
  }

  private func leftUndone(_ name: String) throws {
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.command("s")
    hand.wait(30) { hand.model.copyToSend != nil }
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  private func empty(_ name: String) throws {
    let engines = Engines.samples()
    let windows = Windows(engines: engines, person: Person(engines.work))
    let invoice = Hand(windows)
    invoice.open(files.invoice)
    invoice.command("s")
    invoice.wait(30) { invoice.model.copyToSend != nil }
    invoice.model.save(to: files.folder.appending(path: "Invoice copy.pdf"))
    invoice.settle(1)
    invoice.close()
    let statement = Hand(windows)
    statement.open(files.statement)
    statement.type("b")
    statement.settle(0.3)
    statement.drag(from: statement.onPage(0, 75, 290), to: statement.onPage(0, 190, 290))
    statement.drag(from: statement.onPage(0, 225, 290), to: statement.onPage(0, 350, 290))
    statement.settle(1)
    statement.close()
    let agreement = workedOn(Hand(windows))
    agreement.settle(1)
    agreement.close()
    let hand = Hand(windows)
    Task { await windows.updateRecents() }
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }
}
