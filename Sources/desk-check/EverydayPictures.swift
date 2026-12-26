import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

// What an everyday job needs besides: selecting and marking words, adding files, going to a page,
// and the windows of the help.

extension Pictures {
  func drawEveryday() throws {
    try draw("more-words", words)
    try draw("more-highlight", highlight)
    try draw("more-several", several)
    try draw("more-drop", drop)
    try draw("more-also-written", alsoWritten)
    try draw("more-page", goToPage)
    try draw("more-signing", signing)
    try drawSigning()
    try draw("more-left-out", leftOut)
    try draw("more-dark-pages", darkPages)
    try draw("more-all-pages", allPages)
    try draw("more-picking", picking)
    for section in HelpSection.allCases {
      try draw("more-help-\(section.rawValue)") { name in
        let menu = MainMenu.make(for: AppDelegate(engines: .standIns()))
        try take(name, Guide().makeHelp(for: menu, at: section, reports: true))
      }
    }
    try draw("more-about") { name in
      let icon = NSImage(contentsOf: URL(filePath: "Resources/AppIcon.icns"))
      try take(name, Guide().makeAbout(icon: icon, project: URL(string: "https://example.com")))
    }
  }

  private func take(_ name: String, _ window: NSWindow) throws {
    window.alphaValue = 0
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    try Snapshot.write(
      Snapshot.framed(snapshot.picture(of: window), window),
      to: folder.appending(path: name + ".png"))
    print(name)
    window.close()
  }

  private func openAgreement() -> Hand {
    let hand = Hand(engines: .samples())
    hand.open(files.agreement)
    hand.model.choose(nil)
    hand.wait { !hand.desk.wordsAreMissing }
    return hand
  }

  /// From the middle of one line to the middle of another, with a name blacked out between them.
  private func words(_ name: String) throws {
    let hand = openAgreement()
    hand.type("b")
    hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
    hand.model.choose(nil)
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.drag(from: hand.onPage(0, 104, 526), to: hand.onPage(0, 218, 553))
    hand.settle(0.4)
    try take(name, hand)
    hand.close()
  }

  private func openNumbered(_ size: CGSize = Measure.openingWindow) throws -> Hand {
    let hand = Hand(engines: .samples(), size: size)
    hand.open(try files.add(Papers.report(9), named: "Handbook.pdf"))
    hand.model.choose(nil)
    hand.settle(1)
    return hand
  }

  /// Two pages are left out, and two others are chosen.
  private func leftOut(_ name: String) throws {
    let hand = try openNumbered(Measure.smallestWindow)
    for _ in 0..<2 { hand.choose("Leave Out Page") }
    hand.choose("Go to the Small Pages")
    hand.press(.down, flags: .shift)
    hand.settle(1)
    try take(name, hand)
    hand.close()
  }

  /// The paper is dark, on the desk and among the small pages.
  private func darkPages(_ name: String) throws {
    let hand = try openNumbered()
    hand.choose("Leave Out Page")
    hand.choose("Dark Paper")
    hand.settle(2)
    try take(name, hand)
    hand.choose("Dark Paper")
    hand.close()
  }

  private func allPages(_ name: String) throws {
    let hand = try openNumbered()
    for _ in 0..<2 { hand.choose("Leave Out Page") }
    hand.command("3", .option)
    hand.settle(0.6)
    hand.press(.right, flags: .shift)
    hand.settle(1.5)
    try take(name, hand)
    hand.close()
  }

  /// One of the picked pages was left out, and a number is typed that no page has.
  private func picking(_ name: String) throws {
    let hand = try openNumbered(Measure.smallestWindow)
    hand.choose("Leave Out Page")
    hand.press("Pick pages")
    hand.settle(0.6)
    hand.press("Page 1")
    hand.press("Page 3")
    // A click would wait there for a real mouse.
    func fields(in view: NSView) -> [NSTextField] {
      ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(fields)
    }
    // The one for the numbers stands higher than the one for the name.
    let numbers = fields(in: hand.window.contentView ?? NSView()).filter(\.isEditable)
      .max { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
    hand.window.makeFirstResponder(numbers)
    hand.settle(0.2)
    hand.command("a")
    hand.type("1, 3-4, 88")
    hand.settle(1.5)
    try take(name, hand)
    hand.close()
  }

  /// One highlight that is there and selected, and one that is being drawn.
  private func highlight(_ name: String) throws {
    let hand = openAgreement()
    hand.scroll(342)
    hand.waitUntilSharp()
    hand.type("h")
    hand.drag(from: hand.onPage(0, 192, 526), to: hand.onPage(0, 134, 539))
    hand.drag(from: hand.onPage(0, 190, 392), to: hand.onPage(0, 300, 392))
    hand.click(hand.onPage(0, 200, 526))
    hand.model.choose(nil)
    hand.click(hand.onPage(0, 200, 526))
    hand.settle(0.4)
    try take(name, hand)
    hand.close()
  }

  private func several(_ name: String) throws {
    let hand = workedOn(Hand(engines: .samples()))
    hand.model.choose(nil)
    hand.click(hand.onPage(0, 172, 390))
    hand.click(hand.onPage(0, 400, 403), flags: .command)
    hand.click(hand.onPage(0, 470, 406), flags: .command)
    hand.settle(0.5)
    try take(name, hand)
    hand.close()
  }

  /// Two files held over the gap between the first two pages.
  private func drop(_ name: String) throws {
    let hand = openAgreement()
    hand.scroll(480)
    hand.waitUntilSharp()
    hand.hold([files.form, files.invoice], over: hand.onPage(0, 300, 740))
    hand.settle(0.3)
    try take(name, hand)
    hand.close()
  }

  /// A name is covered in the letter and was left under the signature.
  private func alsoWritten(_ name: String) throws {
    let hand = Hand(engines: .samples(hasSignature: true))
    hand.open(files.agreement)
    hand.type("b")
    hand.wait { !hand.desk.wordsAreMissing }
    hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
    hand.model.sign(.blank(BlankPlace(page: hand.model.packet.pages[1].id, blank: "tenant")))
    hand.command("s", .shift)
    hand.wait(40) { hand.model.copyToSend != nil }
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }

  /// Sign in hand, with the signature it uses, and a black area that is selected.
  private func signing(_ name: String) throws {
    let hand = Hand(engines: .samples(hasSignature: true))
    hand.open(files.agreement)
    hand.type("b")
    hand.wait { !hand.desk.wordsAreMissing }
    hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
    hand.press(.escape)
    hand.type("s")
    hand.click(hand.onPage(0, 190, 526))
    hand.settle(1)
    try take(name, hand)
    hand.close()
  }

  private func goToPage(_ name: String) throws {
    let hand = openAgreement()
    hand.command("g", .option)
    hand.settle(0.6)
    try take(name, hand)
    hand.close()
  }
}
