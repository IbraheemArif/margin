import AppKit
import MarginApp
import MarginCore

/// What lies at a place of a window, by its own name. Only the log hears of it. Places are from the top left of the window.
@MainActor
enum Naming {
  static func name(at point: CGPoint, in window: NSWindow, words: String) -> String {
    let near = words.isEmpty ? "" : ", “\(words)”"
    if let paper = paper(at: point, in: window) {
      let place = "page \(paper.number) at \(Int(paper.place.x)), \(Int(paper.place.y))"
      let under = CGPoint(x: paper.place.x, y: paper.page.size.height - paper.place.y)
      let mark = paper.page.marks.last { $0.frame.insetBy(dx: -3, dy: -3).contains(under) }
      return place + (mark.map { ", on \(describe($0))" } ?? "") + near
    }
    guard let element = element(at: point, in: window) else { return "nothing to press" + near }
    return "\(element.role): \(element.name.isEmpty ? words : element.name)"
  }

  static func isNothing(at point: CGPoint, in window: NSWindow) -> Bool {
    paper(at: point, in: window) == nil && element(at: point, in: window) == nil
  }

  /// The little label that the Mac shows after a moment.
  static func label(at point: CGPoint, in window: NSWindow) -> String? {
    var view = hit(point, window)
    while let next = view {
      if let label = next.toolTip, !label.isEmpty { return label }
      view = next.superview
    }
    guard let help = element(at: point, in: window)?.help, !help.isEmpty else { return nil }
    return help
  }

  private static func hit(_ point: CGPoint, _ window: NSWindow) -> NSView? {
    window.contentView?.superview?.hitTest(CGPoint(x: point.x, y: window.frame.height - point.y))
  }

  private static func paper(at point: CGPoint, in window: NSWindow) -> (page: Page, number: Int, place: CGPoint)? {
    guard let controller = window.windowController as? DocumentWindowController, let desk = controller.desk,
      let view = hit(point, window), view === desk.view || view.isDescendant(of: desk.view)
    else { return nil }
    return controller.onPaper(CGPoint(x: point.x, y: window.frame.height - point.y))
  }

  // MARK: Controls

  struct Element {
    let role: String
    let name: String
    let help: String
    let area: CGRect
  }

  private static let plain: Set<String> = [
    "AXGroup", "AXWindow", "AXScrollArea", "AXUnknown", "AXApplication", "AXToolbar", "AXSplitGroup",
  ]

  /// The smallest thing there that says something about itself, the way VoiceOver finds it.
  static func element(at point: CGPoint, in window: NSWindow) -> Element? {
    // SwiftUI only tells what is in a window once an app for that has asked.
    let asked = "accessibilityEnhancedUserInterface"
    if NSApplication.shared.value(forKey: asked) as? Bool != true {
      NSApplication.shared.setValue(true, forKey: asked)
      RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
    let place = window.convertPoint(toScreen: CGPoint(x: point.x, y: window.frame.height - point.y))
    var view = hit(point, window)
    while let next = view, !NSStringFromClass(type(of: next)).contains("Host"), next.superview !== window.contentView {
      view = next.superview
    }
    guard let view = view ?? window.contentView else { return nil }
    var best: Element?
    func look(_ object: NSObject, _ depth: Int) {
      guard depth < 40, (object as? NSView)?.isHidden != true else { return }
      let area = (value("accessibilityFrame", of: object) as? NSValue)?.rectValue ?? .zero
      let holds = area.contains(place)
      if holds, let role = ask("accessibilityRole", object) as? String, !plain.contains(role) {
        let name =
          [
            ask("accessibilityLabel", object), ask("accessibilityTitle", object),
            ask("accessibilityPlaceholderValue", object), ask("accessibilityValue", object),
          ]
          .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        let new = Element(
          role: role.replacing("AX", with: "").lowercased(), name: String(name.prefix(80)),
          help: ask("accessibilityHelp", object) as? String ?? "", area: area)
        if best.map({ new.area.width * new.area.height <= $0.area.width * $0.area.height }) ?? true { best = new }
      }
      // An element without a place may have children with one.
      guard holds || area.isEmpty else { return }
      for child in ask("accessibilityChildren", object) as? [NSObject] ?? [] { look(child, depth + 1) }
    }
    look(view, 0)
    return best
  }

  private static func ask(_ name: String, _ object: NSObject) -> Any? {
    let question = NSSelectorFromString(name)
    return object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
  }

  private static func value(_ name: String, of object: NSObject) -> Any? {
    object.responds(to: NSSelectorFromString(name)) ? object.value(forKey: name) : nil
  }

  // MARK: Marks

  static func describe(_ mark: Mark) -> String {
    let what =
      switch mark.kind {
      case .pen: "a line by hand"
      case .highlighter, .highlight: "a highlight"
      case .line: "a line"
      case .arrow: "an arrow"
      case .box: "a box"
      case .circle: "a circle"
      case .figure(let figure): "a \(figure.form.rawValue)"
      case .stamp(let stamp): "the stamp “\(stamp.text)”"
      case .text(let note): "the text “\(note.text)”"
      case .answer(let answer): "the answer “\(answer.value)”"
      case .signature: "a signature"
      case .blackout(let cover):
        (cover.paper == nil ? "black over " : "white over ") + (cover.text.map { "“\($0)”" } ?? "a place")
      case .place: "a place for a signature"
      }
    return what + (mark.remark.map { " with the note “\($0)”" } ?? "")
  }
}
