import CoreFoundation
import Foundation
import Testing

extension WindowTests {
  @Test("The tests go on when the run loop is stopped long after a window has closed")
  func stoppedLate() async throws {
    try await Desk.onRunLoop {}
    // As AppKit does it on a Mac that has much to do.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { CFRunLoopStop(CFRunLoopGetMain()) }
    try await Task.sleep(for: .milliseconds(800))
    try await Desk.onRunLoop {}
  }
}
