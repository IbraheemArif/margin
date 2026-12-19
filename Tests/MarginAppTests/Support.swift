import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Every test that works a window, one after another: they share one keyboard and one pointer.
@MainActor
@Suite("The window", .serialized)
struct WindowTests {}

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
    hand = Hand(engines: engines, size: size ?? Measure.openingWindow)
    let file: URL? =
      switch kind {
      case .form: files.form
      case .agreement: files.agreement
      case .statement: files.statement
      case .nothing: nil
      }
    if let file { try #require(hand.open(file)) }
  }

  var model: DocumentModel { hand.model }
  var desk: DeskController { hand.desk }
  var pages: [Page] { hand.model.packet.pages }
  /// Works at the desk the way someone would, and puts it away afterwards.
  ///
  /// The work is done from the run loop and not from a task. A task on the main actor would keep
  /// the app's own tasks waiting until the test is over.
  static func work(
    _ kind: Kind, hasSignature: Bool = false, size: CGSize? = nil,
    _ work: @escaping @MainActor (Desk) throws -> Void
  ) async throws {
    try await onRunLoop {
      let desk = try Desk(kind, hasSignature: hasSignature, size: size)
      defer { desk.close() }
      try work(desk)
    }
  }

  static func onRunLoop(_ work: @escaping @MainActor () throws -> Void) async throws {
    try await withCheckedThrowingContinuation { done in
      begin { done.resume(with: Result { try work() }) }
    }
  }

  /// Another test may be running the run loop from a task just now. Inside of that the app's tasks
  /// would wait as well, so this one lets it finish first.
  private static func begin(_ work: @escaping @MainActor () -> Void) {
    let timer = Timer(timeInterval: 0.01, repeats: false) { _ in
      MainActor.assumeIsolated {
        var tasksRun = false
        DispatchQueue.main.async { MainActor.assumeIsolated { tasksRun = true } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        if tasksRun { work() } else { begin(work) }
      }
    }
    RunLoop.main.add(timer, forMode: .common)
  }

  func marks(_ page: Int = 0) -> [Mark] { pages[page].marks }

  func close() {
    hand.close()
    files.delete()
  }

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
}
