import AppKit
import DeskKit
import Foundation
import MarginCore
import PrivateStore
import Testing

@testable import MarginApp

extension WindowTests {
  private static func isLaidOut(_ view: NSView?) -> Bool {
    guard let view else { return false }
    return view is DocumentStage || view.subviews.contains { isLaidOut($0) }
  }

  /// A photo that was added to a document is gone from the store. Its work comes back without the page, as a copy, and the
  /// window says so. Whoever presses Escape right before that has seen nothing of it.
  @Test("An opening that is called off keeps nothing of work that lost a file, and the next one says what is missing")
  func calledOffWithALostFile() async throws {
    try await Shelf.work { shelf in
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      first.model.insert([photo], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 } && first.waitUntilKept() && first.quit())
      let records = shelf.place.folder.appending(path: "records")
      let added = try shelf.names("records").map { records.appending(path: $0) }
        .filter { try Data(contentsOf: $0)[10] == Kind.attachment.rawValue }
      try #require(added.count == 1)
      try FileManager.default.removeItem(at: added[0])

      let second = shelf.sit()
      let (hand, controller) = (second.hand, second.hand.controller)
      controller.open(shelf.files.agreement)
      // All of it lies in the window, out of sight, and isn't shown yet.
      let end = Date().addingTimeInterval(20)
      while !Self.isLaidOut(hand.window.contentView), Date() < end { CFRunLoopRunInMode(.defaultMode, 0.001, true) }
      try #require(Self.isLaidOut(hand.window.contentView) && controller.model == nil)
      hand.press(.escape)
      hand.settle(1.5)
      #expect(controller.model == nil && controller.state.phase == .empty)
      #expect(try second.documents.count == 1, "nothing of it is kept")
      #expect(second.quit())

      let third = shelf.sit()
      third.hand.open(shelf.files.agreement)
      #expect(third.hand.boxes() == [box] && third.model.packet.pages.count == 3)
      #expect(third.said.contains { $0.title == "“Photo.jpg” can’t be brought back." }, "\(third.said.map(\.title))")
      #expect(third.quit())
    }
  }
}
