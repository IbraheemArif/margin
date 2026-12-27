import AppKit
import DeskKit
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// Every test that works a window, one after another: they share one keyboard and one pointer.
@MainActor
@Suite("The window", .serialized)
struct WindowTests {}

extension Hand {
  /// Saves the copy from the last look, and waits until it is written or it is said why not.
  func save(to file: URL, as choice: SaveChoice = SaveChoice()) {
    model.save(to: file, as: choice)
    wait(20) { !self.model.isWriting }
  }
}

extension DocumentWindowController {
  /// Whether it shows a file as it is on its disk now. The app never asks a disk like this, on the main thread.
  func shows(_ url: URL) -> Bool { shows(url, FileVersion(url)) }
}

extension FinishedPDFs {
  /// Uses a folder from now on, as if it had been chosen long before.
  func useNow(_ folder: URL) throws { place = .folder(try Self.make(folder, keep)) }
}

/// The two ways everything that moves can be, whatever the Mac says that the tests run on. A test of a movement runs in
/// both of them: with one it moves, and with the other the end is right at once.
enum Movement: CaseIterable, CustomTestStringConvertible {
  case moves, still

  var testDescription: String { self == .moves ? "it moves" : "with Reduce Motion" }
}

/// A window with a made-up document in it, and the folder it is in.
@MainActor
final class Desk {
  let files: SampleFiles
  let hand: Hand
  let engines: Engines

  enum Kind { case form, agreement, statement, nothing }

  init(_ kind: Kind, hasSignature: Bool = false, size: CGSize? = nil) throws {
    let engines = Engines.samples(hasSignature: hasSignature)
    self.engines = engines
    files = try SampleFiles()
    hand = Hand(engines: engines, size: size ?? Hand.usualSize)
    let file: URL? =
      switch kind {
      case .form: files.form
      case .agreement: files.agreement
      case .statement: files.statement
      case .nothing: nil
      }
    if let file {
      try #require(hand.open(file))
      // These tests are about places, which depend on the font. How text matches the page has tests of its own.
      hand.model.inHand.text.matches = false
    }
  }

  var model: DocumentModel { hand.model }
  var desk: DeskController { hand.desk }
  var pages: [Page] { hand.model.packet.pages }
  /// Works at the desk the way someone would, and puts it away afterwards.
  ///
  /// The work is done from the run loop and not from a task. A task on the main actor would keep
  /// the app's own tasks waiting until the test is over.
  static func work(
    _ kind: Kind, _ movement: Movement = .moves, hasSignature: Bool = false, size: CGSize? = nil,
    _ work: @escaping @MainActor (Desk) throws -> Void
  ) async throws {
    try await onRunLoop(movement) {
      let desk = try Desk(kind, hasSignature: hasSignature, size: size)
      defer { desk.close() }
      try work(desk)
    }
  }

  static func onRunLoop(
    _ movement: Movement = .moves, _ work: @escaping @MainActor () throws -> Void
  ) async throws {
    goesOn
    try await withCheckedThrowingContinuation { done in
      begin {
        // The app and SwiftUI go by the same, as on every Mac, whatever the one that this runs on has in its settings.
        let mac = MacThatIsStill(movement == .still)
        ReduceMotion.said = movement == .still
        defer {
          ReduceMotion.said = nil
          mac.letGo()
        }
        try work()
      } then: {
        done.resume(with: $0)
      }
    }
  }

  /// Another test may be running the run loop from a task just now. Inside of that the app's tasks
  /// would wait as well, so this one lets it finish first.
  private static func begin(
    _ work: @escaping @MainActor () throws -> Void, then finish: @escaping @MainActor (Result<Void, any Error>) -> Void
  ) {
    let timer = Timer(timeInterval: 0.01, repeats: false) { _ in
      MainActor.assumeIsolated {
        if tasksRun(), let result = oneLevelDeeper(work) { finish(result) } else { begin(work, then: finish) }
      }
    }
    RunLoop.main.add(timer, forMode: .common)
  }

  private static func tasksRun() -> Bool {
    var tasksRun = false
    DispatchQueue.main.async { MainActor.assumeIsolated { tasksRun = true } }
    RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    return tasksRun
  }

  /// A while after a window has closed, AppKit stops whichever run loop is running then. If that were the outermost one, the
  /// whole process of the tests would end, with code 0, as if everything had passed. On a Mac that has much to do it comes
  /// late, also when the next test is only waiting. So from the first test on, everything runs inside of this one, which
  /// goes on. The process ends as usual when all tests are done.
  private static let goesOn: Void = {
    let timer = Timer(timeInterval: 0, repeats: false) { _ in
      while true { autoreleasepool { _ = CFRunLoopRunInMode(.defaultMode, 1, false) } }
    }
    RunLoop.main.add(timer, forMode: .common)
  }()

  /// The work is done in a run loop of its own as well, so that a stop doesn't end what it waits for.
  ///
  /// Before the work begins there, that run loop can begin another test, and the work would be done from inside of that,
  /// where no file is ever open. So it is asked once more right before. Returns nil if it is so, and nothing was done.
  private static func oneLevelDeeper(_ work: @escaping @MainActor () throws -> Void) -> Result<Void, any Error>? {
    var result: Result<Void, any Error>?
    var end = Date.distantFuture
    let timer = Timer(timeInterval: 0, repeats: false) { _ in
      MainActor.assumeIsolated {
        if tasksRun() { result = Result { try work() } }
        end = Date().addingTimeInterval(0.1)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    while Date() < end { CFRunLoopRunInMode(.defaultMode, 0.02, false) }
    return result
  }

  func marks(_ page: Int = 0) -> [Mark] { pages[page].marks }

  func close() {
    hand.close()
    files.delete()
  }

  func mark(_ id: Mark.ID?) -> Mark? { id.flatMap { id in pages.lazy.compactMap { $0[id] }.first } }

  /// Changes something in the options.
  func set(_ change: (inout ToolOptions) -> Void) {
    var options = model.options
    change(&options)
    model.setOptions(options)
  }

  /// Where a dot of the selected mark is in the window, as it is drawn.
  func dot(_ handle: Mark.Handle) throws -> CGPoint {
    let (page, mark) = try #require(model.selected)
    let place = try #require(desk.sheet(of: page.id).flatMap { mark.dots(on: $0)[handle] })
    let point = desk.view.convert(place, to: nil)
    return CGPoint(x: point.x, y: hand.window.frame.height - point.y)
  }

  /// Moves the pointer, and says what it looks like then.
  func pointer(at place: CGPoint, flags: NSEvent.ModifierFlags = []) -> NSCursor {
    hand.mouse(.mouseMoved, place, flags: flags)
    return desk.pointer
  }

  /// Scrolls until a place on a page is this far from the top of the window.
  func scroll(_ page: Int, _ y: CGFloat, to height: CGFloat) {
    let (distance, before) = (hand.onPage(page, 0, y).y - height, hand.desk.scrolledTo)
    hand.scroll(distance)
    hand.settle(0.2)
    // If much else runs, the window gets to it later, and then the page would move away under the next press.
    guard abs(distance) >= 1, !hand.wait(4, until: { self.hand.desk.scrolledTo != before && !self.hand.desk.isMoving })
    else { return }
    // At the end of the paper there is nowhere to go. Otherwise whoever reads what failed has to know what was in the way.
    let middle = CGPoint(x: hand.window.frame.width / 2, y: hand.window.frame.height / 2)
    let hit = hand.window.contentView?.superview?.hitTest(middle).map { type(of: $0) }
    print("The paper stayed at \(before) when \(distance) was scrolled over \(hit as Any).")
  }

  func readWords() { hand.wait { !self.desk.wordsAreMissing } }

  /// Picks a tool up with its letter.
  func take(_ letter: String) {
    hand.type(letter)
    if letter == "b" { hand.wait { !hand.desk.wordsAreMissing } }
  }
}

extension CGPoint {
  func isNear(_ other: CGPoint, within distance: CGFloat = 0.6) -> Bool {
    hypot(x - other.x, y - other.y) <= distance
  }

  static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
  static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
}

extension Hidden {
  /// Without reading a page, for tests that aren't about where else something is written.
  @MainActor
  static func now(in packet: Packet) -> Hidden {
    var hidden = Hidden(in: packet)
    hidden.sort(Telling.wordsNow(in: hidden.texts))
    return hidden
  }
}

extension PageReading {
  /// Everywhere the same number or name is written, as the last look finds it.
  @MainActor func places(sameAs text: String, in pages: [Page]) async throws -> [MarginCore.LastLook.Place] {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
    try packet.add(.blackout(CGRect(x: 0, y: 0, width: 9, height: 9), text: text), to: packet.pages[0].id)
    var hidden = Hidden(in: packet)
    for page in pages { hidden.look(at: page, printed: try await places(of: hidden, on: page)) }
    return hidden.places(on: pages)
  }
}

extension Telling {
  /// Words of a language and nothing else, or a label. A name or a number is never among them.
  static func isOrdinary(_ text: String) -> Bool { words(in: text).isEmpty }
}

extension CopyName {
  /// For a document with nothing blacked out in it.
  static func plain(_ text: String) -> CopyName { Hidden(in: Packet(everyPage: [], sources: [])).name(text) }
}

extension DocumentModel {
  /// The notes about what somebody else wrote, and those about pages that are crooked.
  var commentFacts: [NoteFact] { noteFacts.filter { if case .comment = $0.target { true } else { false } } }
  var crookedFacts: [NoteFact] { noteFacts.filter { if case .crooked = $0.target { true } else { false } } }
}

extension Hiding {
  /// These places as if they had been found, each as a detail of its own.
  @MainActor
  static func showing(_ found: [PrivatePlace], in model: DocumentModel) -> Hiding {
    let details = found.map { PrivateDetail(kind: $0.kind, text: $0.place.text, places: [$0.place], beginsOn: true) }
    var hiding = Hiding()
    hiding.choice = PrivateChoice(PrivateFindings(details, on: model.packet.pages.map(\.id)))
    hiding.progress = nil
    return hiding
  }
}
