import AppKit
import MarginCore
import MarginUI

/// What VoiceOver finds on the desk: the pages, and on each its links, blanks and marks. Each can be gone
/// to and used without a pointer.
@MainActor
final class DeskAccessibility {
  private unowned let desk: DeskController
  private var pages: [Page.ID: SpokenElement] = [:]
  private var children: [Page.ID: [NSAccessibilityElement]] = [:]

  init(_ desk: DeskController) {
    self.desk = desk
    desk.model.links.onFound = { [weak self] in self?.children[$0] = nil }
  }

  private var model: DocumentModel { desk.model }

  func changed() {
    children = [:]
    let ids = Set(model.packet.pages.map(\.id))
    pages = pages.filter { ids.contains($0.key) }
    if NSWorkspace.shared.isVoiceOverEnabled {
      NSAccessibility.post(element: desk.view, notification: .layoutChanged)
    }
  }

  /// For what changed without anything on the screen that VoiceOver would read by itself.
  func say(_ words: String) {
    guard NSWorkspace.shared.isVoiceOverEnabled else { return }
    NSAccessibility.post(
      element: desk.view.window ?? desk.view, notification: .announcementRequested,
      userInfo: [
        .announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
      ])
  }

  var elements: [SpokenElement] {
    model.packet.pages.map { page in
      if let known = pages[page.id] { return known }
      let element = element(for: page.id)
      pages[page.id] = element
      return element
    }
  }

  func element(at point: NSPoint) -> NSAccessibilityElement? {
    guard let window = desk.view.window else { return nil }
    let place = desk.view.convert(window.convertPoint(fromScreen: point), from: nil)
    guard let index = desk.layout.nearestPage(to: place),
      desk.layout.sheets[index].frame.contains(place), elements.indices.contains(index)
    else { return nil }
    let inside = parts(of: desk.layout.sheets[index].id).last {
      $0.accessibilityFrame().contains(point)
    }
    return inside ?? elements[index]
  }

  private func frame(_ area: CGRect, on page: Page.ID) -> CGRect {
    guard let sheet = desk.sheet(of: page), let window = desk.view.window else { return .zero }
    return window.convertToScreen(desk.view.convert(sheet.onDesk(area), to: nil))
  }

  // MARK: Pages

  private func element(for id: Page.ID) -> SpokenElement {
    SpokenElement(
      Speech(
        role: { .group },
        label: { [unowned self] in
          let number = (self.model.packet.index(of: id) ?? 0) + 1
          return "Page \(number) of \(self.model.packet.pages.count)"
        },
        frame: { [unowned self] in
          guard let page = self.model.page(id) else { return .zero }
          return self.frame(CGRect(origin: .zero, size: page.size), on: id)
        },
        // What is printed on the page, so that it can be read as well as worked on.
        value: { [unowned self] in
          guard let (file, index) = self.model.page(id)?.source else { return nil }
          let words = file.withPage(index) { $0.string ?? "" } ?? ""
          guard words.isEmpty, let page = self.model.page(id) else { return words }
          // A scan, once it has been read.
          return self.model.texts.words(on: page).map(\.text).joined(separator: " ")
        },
        children: { [unowned self] in self.parts(of: id) },
        press: { [unowned self] in
          self.model.go(to: id)
          return true
        }), in: desk.view)
  }

  private func parts(of id: Page.ID) -> [NSAccessibilityElement] {
    if let known = children[id] { return known }
    guard let page = model.page(id) else { return [] }
    let parent = pages[id]
    let blanks = model.blanks(on: id).map { blank in
      element(for: BlankPlace(page: id, blank: blank.id), in: parent)
    }
    let marks = page.layers.filter { $0.answer == nil }.map { element(for: $0, on: id, in: parent) }
    let links = model.links.all(on: page).filter { model.leadsSomewhere($0, on: page) }
      .map { element(for: $0, on: id, in: parent) }
    children[id] = links + blanks + marks
    return links + blanks + marks
  }

  // MARK: Links

  private func element(for link: PageLink, on id: Page.ID, in parent: SpokenElement?) -> SpokenElement {
    let middle = CGPoint(x: link.area.midX, y: link.area.midY)
    return SpokenElement(
      Speech(
        role: { .link },
        label: { [unowned self] in
          guard let page = self.model.page(id) else { return nil }
          let words = self.model.texts.words(on: page)
            .filter { link.area.contains(CGPoint(x: $0.area.midX, y: $0.area.midY)) }
          if !words.isEmpty { return words.map(\.text).joined(separator: " ") }
          return switch link.target {
          case .page(let index): "Page \(index + 1)"
          case .web(let address): address.host() ?? address.absoluteString
          }
        },
        frame: { [unowned self] in self.frame(link.area, on: id) },
        press: { [unowned self] in
          // Not if something black lies over it by now.
          guard let page = self.model.page(id), self.model.links.link(at: middle, on: page) != nil else { return false }
          self.model.follow(link, on: page)
          return true
        }), in: parent)
  }

  // MARK: Blanks

  private func element(for place: BlankPlace, in parent: SpokenElement?) -> SpokenElement {
    let model = model
    func blank() -> FormBlank? { model.blank(at: place) }
    return SpokenElement(
      Speech(
        role: {
          switch blank()?.kind {
          case .tick: .checkBox
          case .signature: .button
          default: .textField
          }
        },
        label: {
          blank().map { blank in blank.choice.map { "\($0.name), \(blank.name)" } ?? blank.name }
        },
        frame: { [unowned self] in blank().map { self.frame($0.area, on: place.page) } ?? .zero },
        value: {
          guard let blank = blank() else { return nil }
          let answer = model.answer(in: place)?.answer
          switch blank.kind {
          case .tick: return answer == nil ? 0 : 1
          case .signature: return model.isEmpty(blank, at: place) ? "not signed" : "signed"
          case .line, .block, .comb: return answer?.value ?? ""
          }
        },
        help: {
          guard let blank = blank(), let value = model.suggestion(for: blank, at: place) else { return nil }
          return blank.date == nil ? "Your details have \(value)" : "Today is \(TodaysDate.spoken())"
        },
        isFocused: { model.activeBlank == place },
        focus: { if model.activeBlank != place { model.goToBlank(place) } },
        press: {
          model.goToBlank(place)
          if blank()?.kind == .tick { model.toggleTick(place) }
          if blank()?.kind == .signature { model.sign(.blank(place)) }
          return true
        },
        setText: { text in
          guard let kind = blank()?.kind, kind != .tick, kind != .signature else { return }
          model.write(text, in: place)
        },
        actions: {
          var actions: [(name: String, perform: () -> Void)] = []
          if let blank = blank(), let value = model.suggestion(for: blank, at: place) {
            actions.append(
              (Words.current.margin.useNamed(value), { model.useSuggestion(at: place) }))
          }
          if let blank = blank(), model.savable(for: blank, at: place) != nil {
            actions.append((Words.current.margin.saveForLater, { model.save(at: place) }))
          }
          if let blank = blank(), model.isEmpty(blank, at: place) {
            actions.append((Words.current.menus.notABlank, { model.ignore(place) }))
          }
          return actions
        }), in: parent)
  }

  // MARK: Marks

  private func element(for mark: Mark, on page: Page.ID, in parent: SpokenElement?)
    -> SpokenElement
  {
    let (model, id) = (model, mark.id)
    func now() -> Mark? { model.page(page)?[id] }
    let take = { [unowned self] in
      guard let mark = now() else { return }
      model.select(id)
      self.desk.reveal(page, mark.frame, isGentle: true)
    }
    return SpokenElement(
      Speech(
        role: { if case .text = now()?.kind { .textArea } else { .layoutItem } },
        label: { now()?.spokenName },
        frame: { [unowned self] in now().map { self.frame($0.frame, on: page) } ?? .zero },
        value: { if case .text(let note) = now()?.kind { note.text } else { nil } },
        isFocused: { model.selectedMarks.contains(id) },
        focus: take,
        press: {
          take()
          return true
        },
        delete: {
          take()
          model.deleteSelected()
          return true
        },
        // The arrow keys do the same once it is selected.
        actions: {
          let ways: [(String, CGSize)] = [
            ("Move left", CGSize(width: -10, height: 0)),
            ("Move right", CGSize(width: 10, height: 0)),
            ("Move up", CGSize(width: 0, height: 10)),
            ("Move down", CGSize(width: 0, height: -10)),
          ]
          let moves = (now()?.canBeMoved == true ? ways : []).map { name, way in
            (
              name: name,
              perform: {
                take()
                model.nudge(way)
              }
            )
          }
          return moves + [
            (
              now()?.isBlackout == true ? "Put back" : "Delete",
              {
                take()
                model.deleteSelected()
              }
            )
          ]
        }), in: parent)
  }
}

extension Mark {
  /// What VoiceOver calls it.
  var spokenName: String {
    switch kind {
    case .pen: "Drawing"
    case .highlighter, .highlight: "Highlight"
    case .line: "Line"
    case .arrow: "Arrow"
    case .box: "Box"
    case .circle: "Circle"
    case .stamp(let stamp): "Stamp, " + stamp.text
    case .figure(let figure):
      switch figure.form {
      case .star: "Star"
      case .hexagon: "Hexagon"
      case .bubble: "Speech bubble"
      }
    case .text: "Text"
    case .answer: "Answer"
    case .signature: "Signature"
    case .place: "Note"
    case .blackout(let blackout):
      blackout.paper != nil
        ? "Whited out" : "Blacked out" + (blackout.text.map { ", \($0.withoutLoosePunctuation)" } ?? "")
    }
  }
}
