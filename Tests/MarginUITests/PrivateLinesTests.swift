import AppKit
import SwiftUI
import Testing

@testable import MarginUI

/// The lines of the list of private details: where they are, and what the hand and the keys do with them.
@MainActor
@Suite("The lines of the list of private details", .serialized)
struct PrivateLinesTests {
  private typealias Line = PrivateLinesLayout.Line

  private static func kinds(_ counts: [(PrivateKind, Int)], open: Set<PrivateKind> = []) -> [PrivateList.Kind] {
    var start = 0
    return counts.map { kind, count in
      defer { start += count }
      return PrivateList.Kind(
        kind, tick: .all, places: count, covered: count, isOpen: kind.isUsuallyPrivate || open.contains(kind),
        details: start..<start + count)
    }
  }

  @Test("Every line is found by its height, its number and its neighbours, in lists of any length")
  func layout() {
    let lists = [
      [], Self.kinds([(.name, 1)]), Self.kinds([(.date, 40)]), Self.kinds([(.date, 40), (.amount, 3)], open: [.date]),
      Self.kinds([(.tax, 2), (.name, 7), (.company, 3), (.date, 5), (.amount, 9)], open: [.company, .amount]),
      Self.kinds([(.number, 1), (.name, 90_000), (.amount, 90_000)], open: [.amount]),
    ]
    for kinds in lists {
      for theme in [Theme(), Theme(textScale: 1.45)] {
        let layout = PrivateLinesLayout(kinds, theme)
        // All of them, one after another, as they are read.
        let all = kinds.flatMap { kind -> [Line] in
          [.kind(kind.kind)] + (kind.isOpen ? kind.details.map(Line.detail) : [])
        }
        #expect(layout.count == all.count)
        let step = max(all.count / 500, 1)
        var foot: CGFloat = 0
        for index in stride(from: 0, to: all.count, by: step) {
          let line = all[index]
          #expect(layout.line(number: index) == line && layout.number(of: line) == index)
          guard let top = layout.top(of: line) else {
            Issue.record("\(line) is nowhere")
            continue
          }
          #expect(top >= foot, "no two lie on each other")
          foot = top + layout.line
          #expect(layout.line(at: top) == line && layout.line(at: top + layout.line - 0.5) == line)
          #expect(layout.line(1, from: line) == all[min(index + 1, all.count - 1)])
          #expect(layout.line(-1, from: line) == all[max(index - 1, 0)])
          // What has to be drawn for a part of it is just what lies there.
          let seen = layout.lines(from: top + 3, to: top + layout.line * 4.5)
          let there = all[index..<min(index + 8, all.count)].filter { other in
            layout.top(of: other).map { $0 < top + layout.line * 4.5 && $0 + layout.line > top + 3 } ?? false
          }
          #expect(seen == there, "\(line)")
        }
        #expect(foot <= layout.foot && layout.line(at: -1) == nil && layout.line(at: layout.foot + 1) == nil)
      }
    }
  }

  /// What was done with the list, in words.
  private final class Done { var said: [String] = [] }

  private func list(_ kinds: [PrivateList.Kind], height: CGFloat = 200) -> (PrivateLinesScroll, NSWindow, Done) {
    let done = Done()
    let content = PrivateLinesView.Content(
      kinds: kinds, canHide: true, current: nil,
      detail: { .init("Detail \($0)", kind: .name, tick: .all, places: 3, covered: 3) },
      actions: .init(
        tickKind: { done.said.append("tick \($0)") }, tickOnly: { done.said.append("only \($0)") },
        open: { done.said.append("open \($0)") },
        tick: { done.said.append("tick \($0)") }, show: { done.said.append("\($1 ? "back" : "on") \($0)") },
        hide: { done.said.append("hide") }, cancel: {}), theme: Theme())
    let scroll = PrivateLinesScroll(content)
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 296, height: height), styleMask: .borderless, backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    scroll.frame = CGRect(x: 0, y: 0, width: 296, height: height)
    window.contentView?.addSubview(scroll)
    scroll.layoutSubtreeIfNeeded()
    return (scroll, window, done)
  }

  private func click(
    _ line: PrivateLinesLayout.Line, x: CGFloat, in list: PrivateLinesView, up: CGPoint? = nil,
    flags: NSEvent.ModifierFlags = []
  ) {
    guard let window = list.window, let top = list.layout.top(of: line) else { return }
    func event(_ type: NSEvent.EventType, _ place: CGPoint) -> NSEvent? {
      NSEvent.mouseEvent(
        with: type, location: list.convert(place, to: nil), modifierFlags: flags, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }
    let place = CGPoint(x: x, y: top + 14)
    if let down = event(.leftMouseDown, place) { list.mouseDown(with: down) }
    if let up = event(.leftMouseUp, up ?? place) { list.mouseUp(with: up) }
  }

  @Test("A press on the box ticks, one on the words goes there or opens, and whoever lets go elsewhere does nothing")
  func pointer() {
    let (scroll, window, done) = list(Self.kinds([(.name, 2), (.date, 3)]))
    defer { window.close() }
    let lines = scroll.lines
    click(.detail(1), x: 65, in: lines)
    click(.detail(1), x: 120, in: lines)
    click(.kind(.name), x: 38, in: lines)
    click(.kind(.name), x: 100, in: lines)
    click(.kind(.date), x: 38, in: lines)
    click(.kind(.date), x: 100, in: lines)
    #expect(done.said == ["tick 1", "on 1", "tick name", "tick date", "open date"], "names are always open")
    click(.detail(0), x: 65, in: lines, up: CGPoint(x: 120, y: 48))
    click(.detail(0), x: 120, in: lines, up: CGPoint(x: 120, y: 160))
    #expect(done.said.count == 5)
  }

  @Test("With Option, in its menu and with VoiceOver a kind can be the only one that goes")
  func onlyThisKind() throws {
    let (scroll, window, done) = list(Self.kinds([(.number, 2), (.name, 3)]))
    defer { window.close() }
    let lines = scroll.lines
    click(.kind(.number), x: 38, in: lines, flags: .option)
    let top = try #require(lines.layout.top(of: .kind(.number)))
    func menu(_ y: CGFloat) throws -> NSMenu? {
      let place = lines.convert(CGPoint(x: 100, y: y), to: nil)
      return lines.menu(
        for: try #require(
          NSEvent.mouseEvent(
            with: .rightMouseDown, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }
    let item = try #require(try menu(top + 14)?.items.first)
    #expect(item.title == "Only Account Numbers")
    NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item)
    #expect(try menu(top + 14 + lines.layout.line) == nil, "a detail has none")
    let spoken = try #require(lines.accessibilityChildren() as? [PrivateLineElement])
    #expect(spoken[0].accessibilityCustomActions()?.first?.handler?() == true)
    #expect(spoken[1].accessibilityCustomActions() == nil)
    #expect(done.said == ["only number", "only number", "only number"])
  }

  @Test("Whoever closes a kind far down in the list finds it under the pointer, and the room for that goes again")
  func closing() throws {
    let counts: [(PrivateKind, Int)] = [(.name, 20), (.date, 30)]
    let (scroll, window, _) = list(Self.kinds(counts, open: [.date]))
    defer { window.close() }
    let lines = scroll.lines
    let top = try #require(lines.layout.top(of: .kind(.date)))
    lines.scroll(CGPoint(x: 0, y: top - 40))
    #expect(scroll.contentView.bounds.minY == top - 40)
    var content = lines.content
    content.kinds = Self.kinds(counts)
    lines.show(content)
    #expect(scroll.contentView.bounds.minY == top - 40 && lines.layout.top(of: .kind(.date)) == top)
    #expect(lines.frame.height > lines.layout.foot, "there is room under it")
    lines.scroll(.zero)
    #expect(abs(lines.frame.height - lines.layout.foot) < 1, "and nobody needs it any more")
    // Opening another one and closing it moves nothing at the beginning of the list either.
    content.kinds = Self.kinds(counts, open: [.date])
    lines.show(content)
    #expect(scroll.contentView.bounds.minY == 0)
  }

  @Test("The keys go through all lines and bring each into view, above the soft edge")
  func keys() throws {
    let (scroll, window, done) = list(Self.kinds([(.name, 30), (.date, 3)]))
    defer { window.close() }
    let lines = scroll.lines
    #expect(window.makeFirstResponder(lines) && lines.line == .kind(.name))
    func press(_ key: Int, _ code: UInt16) throws {
      let letters = String(try #require(UnicodeScalar(key)))
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)
      lines.keyDown(with: try #require(event))
    }
    for _ in 0..<12 { try press(NSDownArrowFunctionKey, 125) }
    #expect(lines.line == .detail(11))
    let area = try #require(lines.layout.top(of: .detail(11)))
    let seen = scroll.contentView.bounds
    #expect(
      area >= seen.minY + PrivateLinesScroll.softTop && area + 28 <= seen.maxY - PrivateLinesScroll.softFoot + 0.5)
    try press(NSRightArrowFunctionKey, 124)
    try press(NSLeftArrowFunctionKey, 123)
    try press(0x20, 49)
    try press(NSEndFunctionKey, 119)
    try press(NSRightArrowFunctionKey, 124)
    try press(0x0D, 36)
    #expect(done.said == ["on 11", "back 11", "tick 11", "open date", "hide"])
  }
}
