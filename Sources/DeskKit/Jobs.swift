import AppKit
import MarginApp
import MarginCore
import PDFKit

/// Whole jobs from the first click to the bytes of the finished copy. Both the tests and
/// `desk-check jobs` do them.
@MainActor
public final class Job {
  /// What wasn't as it should be.
  public private(set) var problems: [String] = []
  private let say: (String) -> Void

  public init(say: @escaping (String) -> Void = { _ in }) { self.say = say }

  private func check(_ what: String, _ isSo: Bool) {
    say((isSo ? "  ok      " : "  FAILED  ") + what)
    if !isSo { problems.append(what) }
  }

  /// Opens a form, fills it in with nothing but the keyboard, saves the copy and reads it.
  public func fillForm() throws {
    say("Filling in a form")
    let files = try SampleFiles()
    defer { files.delete() }
    let before = try Data(contentsOf: files.form)
    let hand = Hand(engines: .samples())
    defer { hand.close() }
    check("it opens", hand.open(files.form))
    check("filling is ready by itself", hand.model.tool == .fill)
    check("eight things wait", hand.model.waitingCount == 8)
    let answers = [
      "Nora Ellis", "555-0104", "14 Alder Lane, Apartment 3", "Port Ellery", "PE4 7LN", "Olive",
      "14052019",
    ]
    for answer in answers {
      hand.press(.tab)
      hand.type(answer)
    }
    hand.press(.tab)
    hand.key(" ", code: 49)
    // Nobody has to fill in the last one, so only Return goes there.
    hand.press(.enter)
    hand.press(.enter)
    hand.type("Afraid of the vacuum cleaner.")
    hand.press(.escape)
    check("nothing is left", hand.model.waitingCount == 0)
    check("the margin says so", hand.desk.margin.head.title == "Ready to send")

    let copy = try finish(hand, files)
    let text = copy.string ?? ""
    for answer in ["Nora Ellis", "Apartment 3", "Port Ellery", "Olive", "vacuum cleaner"] {
      check("“\(answer)” is in the copy", text.contains(answer))
    }
    check("the form itself is as it was", try Data(contentsOf: files.form) == before)

    undoAndRedo(hand)
  }

  /// Marks, blacks out, holds back and signs an agreement, and takes the copy apart.
  public func signAgreement() throws {
    say("Signing an agreement")
    let files = try SampleFiles()
    defer { files.delete() }
    let before = try Data(contentsOf: files.agreement)
    let hand = Hand(engines: .samples())
    defer { hand.close() }
    check("it opens", hand.open(files.agreement))
    let third = hand.model.packet.pages[2].id

    hand.type("d")
    hand.drag(
      Writing.roughCircle(in: CGRect(x: 172, y: 374, width: 160, height: 32)).map {
        hand.onPage(0, $0.x, $0.y)
      }, rest: 0.6)
    check("a rough circle becomes a clean one", hand.model.packet.undoName == "Draw Circle")

    hand.type("b")
    hand.wait { !hand.desk.wordsAreMissing }
    hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
    let covered = hand.model.packet.pages[0].marks.compactMap { $0.blackout?.text }
    check("the black snaps to the words", covered == ["Passport 5550104728"])

    hand.model.holdBack([third])
    check("page 3 is held back", hand.model.packet.pages.count == 2)
    hand.settle(0.8)

    hand.type("s")
    hand.model.desk?.reveal(hand.model.packet.pages[1].id, nil, isGentle: false)
    // Further down the page.
    hand.scroll(200)
    hand.waitUntilSharp()
    hand.click(hand.onPage(1, 400, 622))
    let isAsked = if case .signature(.blank) = hand.model.sheet { true } else { false }
    check("the first time, the pad opens", isAsked)
    hand.settle(0.5)
    writeName(hand)
    hand.settle(0.5)
    let signature = hand.model.packet.pages[1].marks.first { $0.isSignature }
    check("the line is signed", signature != nil && hand.model.waitingCount == 0)

    let copy = try finish(hand, files)
    check("two pages are in it", copy.pageCount == 2)
    let bytes = copy.dataRepresentation() ?? Data()
    for secret in ["5550104728", "2,100", "vacuum"] {
      check(
        "“\(secret)” isn’t in it",
        !(copy.string ?? "").contains(secret) && bytes.range(of: Data(secret.utf8)) == nil)
    }
    check("its words can still be found", (copy.string ?? "").contains("storage room"))
    check("the agreement itself is as it was", try Data(contentsOf: files.agreement) == before)

    undoAndRedo(hand)
  }

  /// Writes a name on the signature pad, which is open, and keeps it.
  public func writeName(_ hand: Hand) {
    let size = hand.window.frame.size
    let corner = CGPoint(x: (size.width - 640) / 2, y: size.height / 2 - 192 + 97)
    for line in Writing.name() {
      hand.drag(line.map { CGPoint(x: corner.x + $0.x, y: corner.y + $0.y) }, pace: 0.014)
    }
    hand.settle(0.3)
    hand.click(CGPoint(x: (size.width + 640) / 2 - 76, y: size.height / 2 + 192 - 32))
  }

  /// Takes the last look and saves the copy.
  private func finish(_ hand: Hand, _ files: SampleFiles) throws -> PDFDocument {
    check("nothing can go out before the last look", hand.model.copyToSend == nil)
    hand.command("s")
    // A short document can be ready by the time anyone looks.
    let isOpen = if case .lastLook = hand.model.sheet { true } else { false }
    check("the last look opens at once", isOpen)
    check("the copy is made and read back", hand.wait(40) { hand.model.copyToSend != nil })
    if case .lastLook(.ready(let rows)) = hand.model.sheet {
      for row in rows { say("          \(row.label): \(row.value)") }
    } else {
      check("the copy is ready", false)
    }
    let place = files.folder.appending(path: "Finished.pdf")
    hand.model.save(to: place)
    check("the copy is written", hand.wait(20) { !hand.model.isWriting })
    let copy = PDFDocument(url: place)
    check("a PDF was saved", copy != nil)
    check("nothing is left in the outbox", !hand.model.outbox.hasFiles)
    return copy ?? PDFDocument()
  }

  /// Takes everything back to the start, and does it again.
  private func undoAndRedo(_ hand: Hand) {
    func state() -> SavedWork { hand.model.packet.savedWork }
    let end = state()
    var steps = 0
    while hand.model.packet.canUndo, steps < 500 {
      hand.command("z")
      steps += 1
    }
    check("\(steps) steps are taken back", steps > 0)
    let packet = hand.model.packet
    check(
      "nothing is left of them",
      packet.pages.allSatisfy { $0.marks.isEmpty } && packet.heldBack.isEmpty)
    for _ in 0..<steps { hand.command("z", .shift) }
    check("and done again, all of it", state() == end && !hand.model.packet.canRedo)
  }
}
