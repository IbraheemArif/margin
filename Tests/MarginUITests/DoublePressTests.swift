import AppKit
import Testing

@testable import MarginUI

@MainActor
@Suite("Two presses in a row")
struct DoublePressTests {
  /// What macOS counts for the press that is tried.
  @MainActor
  final class Mouse {
    var clicks: Int? = 1
  }

  /// Time that only passes when a test says so.
  @MainActor
  final class Clock {
    var now: TimeInterval = 100
  }

  @Test("The second half of a double click does nothing, and the press after it counts again")
  func doubleClick() {
    let mouse = Mouse()
    let press = DoublePress { mouse.clicks }
    #expect(!press.isSecond(on: "draw"))
    mouse.clicks = 2
    #expect(press.isSecond(on: "draw"))
    mouse.clicks = 3
    #expect(!press.isSecond(on: "draw"))
  }

  @Test("A quick press on something else is meant, unless it is the second half of a double click")
  func quickPresses() {
    let mouse = Mouse()
    let press = DoublePress { mouse.clicks }
    #expect(!press.isLeftOver(on: "name"))
    // The hand went to another note and pressed there at once. macOS counts that as one click.
    #expect(!press.isLeftOver(on: "telephone"))
    #expect(!press.isLeftOver(on: "date"))
    // The same place again, where the next note has moved up.
    mouse.clicks = 2
    #expect(press.isLeftOver(on: "postcode"))
    mouse.clicks = 1
    #expect(!press.isLeftOver(on: "postcode"))
  }

  @Test("A note and then its own button are two presses")
  func noteAndButton() {
    let press = DoublePress { 2 }
    #expect(!press.isLeftOver(on: "name"))
    #expect(!press.isLeftOver(on: "name"))
  }

  @Test("What a press has opened isn't closed by its second half, but by a press somewhere else")
  func opened() {
    #expect(DoublePress { 2 }.isSecond())
    #expect(!DoublePress { 1 }.isSecond())
  }

  @Test("Without a mouse the time between them decides")
  func keys() {
    let clock = Clock()
    let press = DoublePress(time: { clock.now }) { nil }
    #expect(!press.isSecond(on: "draw"))
    #expect(press.isSecond(on: "draw"))
    #expect(!press.isSecond(on: "draw"))
    #expect(press.isLeftOver(on: "text"))
    clock.now += NSEvent.doubleClickInterval * 1.2
    #expect(!press.isLeftOver(on: "draw"))
  }

  @Test("A second press that is held for a while is still the second half")
  func held() {
    let (mouse, clock) = (Mouse(), Clock())
    let press = DoublePress(time: { clock.now }) { mouse.clicks }
    #expect(!press.isLeftOver(on: "name"))
    clock.now += NSEvent.doubleClickInterval * 1.2
    mouse.clicks = 2
    #expect(press.isLeftOver(on: "telephone"))
  }
}
