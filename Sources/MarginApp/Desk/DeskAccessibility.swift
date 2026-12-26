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
  /// Whether private details were still being looked for.
  private var wasLooking = false
  /// What was said last, whether or not anybody listened.
  private(set) var said = ""

  init(_ desk: DeskController) {
    self.desk = desk
    desk.model.links.onFound = { [weak self] in self?.children[$0] = nil }
  }

  private var model: DocumentModel { desk.model }

  func changed() {
    children = [:]
    for page in pages.keys where model.packet.index(of: page) == nil { pages[page] = nil }
    sayWhatWasFound()
    if NSWorkspace.shared.isVoiceOverEnabled {
      NSAccessibility.post(element: desk.view, notification: .layoutChanged)
    }
  }

  /// For what changed without anything on the screen that VoiceOver would read by itself.
  func say(_ words: String) {
    said = words
    guard NSWorkspace.shared.isVoiceOverEnabled else { return }
    NSAccessibility.post(
      element: desk.view.window ?? desk.view, notification: .announcementRequested,
      userInfo: [
        .announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
      ])
  }

  private func sayWhatWasFound() {
    let hiding = model.hiding
    if wasLooking, let choice = hiding?.choice {
      let (words, chosen) = (Words.current.hiding, choice.chosen)
      // Whoever only hears it has to hear of a page that couldn't be read as well.
      let left = words.unread(model.unreadPages)
      say(
        choice.findings.isEmpty
          ? words.none + ". " + (left ?? words.noneMeans)
          : words.ready(chosen.details, chosen.places) + (left.map { " " + $0 } ?? ""))
    }
    wasLooking = hiding?.progress != nil
  }

  /// The keys have reached one of the private places, or switched it.
  func sayPlaceInHand() {
    guard let hiding = model.hiding, let index = hiding.inHand else { return }
    let words = Words.current.hiding
    say(name(of: hiding.found[index]) + ", " + (hiding.isCovered(index) ? words.goes : words.isLeft))
  }

  private func name(of item: PrivatePlace) -> String {
    Words.current.hiding.kind(item.kind) + ", " + item.place.text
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
          self.model.page(id).flatMap(self.words(on:))
        },
        children: { [unowned self] in self.parts(of: id) },
        press: { [unowned self] in
          if self.putDownCarried(on: id) { return true }
          self.model.go(to: id)
          return true
        }), in: desk.view)
  }

  /// What can be read on a page, without what is covered or cut off: nobody else sees that either.
  private func words(on page: Page) -> String? {
    if let text = model.texts.text(on: page) { return text.text(of: 0..<text.count, except: page.blackAreas) }
    // A scan is heard once it has been read, and so is a page with something covered.
    model.texts.read(page)
    guard page.blackAreas.isEmpty, !page.isTrimmed, let (file, index) = page.source else { return nil }
    return file.withPage(index) { $0.string ?? "" }
  }

  /// Something that was saved goes onto the page that was pressed, where one can see it.
  private func putDownCarried(on id: Page.ID) -> Bool {
    guard let carried = model.carried, let page = model.page(id), let sheet = desk.sheet(of: id) else { return false }
    let isSeen = desk.sees(id)
    let part = isSeen ? sheet.frame.intersection(desk.visible) : sheet.frame
    let place = sheet.onPage(CGPoint(x: part.midX, y: part.midY))
    guard model.putDown(carried, at: place, on: page) else { return false }
    if !isSeen { model.look(at: id, CGRect(x: place.x - 30, y: place.y - 20, width: 60, height: 40)) }
    return true
  }

  private func parts(of id: Page.ID) -> [NSAccessibilityElement] {
    if let known = children[id] { return known }
    guard let page = model.page(id) else { return [] }
    let parent = pages[id]
    if let hiding = model.hiding {
      // Until somebody has decided about them there is nothing else to be done on a page.
      let places = hiding.places(on: id).filter(hiding.isMarked)
        .map { element(forPrivatePlace: $0, hiding.found[$0], in: parent) }
      children[id] = places
      return places
    }
    let blanks = model.blanks(on: id).map { blank in
      element(for: BlankPlace(page: id, blank: blank.id), in: parent)
    }
    let marks = page.layers.filter { $0.answer == nil }.map { element(for: $0, on: id, in: parent) }
    // One under black can't be pressed, so nobody has to hear of it.
    let black = page.blackAreas
    let open = model.links.all(on: page).filter { link in
      model.leadsSomewhere(link, on: page)
        && !black.contains { $0.contains(CGPoint(x: link.area.midX, y: link.area.midY)) }
    }
    let links = open.map { element(for: $0, on: id, in: parent) }
    children[id] = links + blanks + marks
    return links + blanks + marks
  }

  // MARK: Private places

  private func element(forPrivatePlace index: Int, _ item: PrivatePlace, in parent: SpokenElement?) -> SpokenElement {
    let model = model
    /// Nil if another search has found other things meanwhile.
    func now() -> Hiding? { model.hiding.flatMap { $0.isMarked(index) && $0.found[index] == item ? $0 : nil } }
    return SpokenElement(
      Speech(
        role: { .checkBox },
        label: { [unowned self] in self.name(of: item) },
        frame: { [unowned self] in
          item.place.areas.map { self.frame($0, on: item.place.page) }.reduce(.null) { $0.union($1) }
        },
        value: { now()?.isCovered(index) == true ? 1 : 0 },
        isFocused: { now()?.inHand == index },
        focus: { if now() != nil { model.goToPrivatePlace(index) } },
        press: {
          guard now() != nil else { return false }
          model.toggleHiding(at: index)
          return true
        }), in: parent)
  }

  // MARK: Links

  private func element(for link: PageLink, on id: Page.ID, in parent: SpokenElement?) -> SpokenElement {
    let middle = CGPoint(x: link.area.midX, y: link.area.midY)
    return SpokenElement(
      Speech(
        role: { .link },
        label: { [unowned self] in
          guard let page = self.model.page(id) else { return nil }
          let words = self.model.texts.words(on: page).filter { word in
            link.area.contains(CGPoint(x: word.area.midX, y: word.area.midY))
          }
          // What is covered isn't said, and neither is the address behind it, which may say the same.
          let black = page.blackAreas
          let open = words.filter { word in !black.contains(where: word.area.isTouched) }
          if !words.isEmpty { return open.isEmpty ? nil : open.map(\.text).joined(separator: " ") }
          // Nobody knows which words it belongs to, and some of them may be under the black.
          if black.contains(where: link.area.intersects) { return nil }
          return switch link.target {
          case .page(let index): "Page \(index + 1)"
          case .web(let address): address.goal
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
          if model.putDownCarried(in: place) { return true }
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
              (Words.current.margin.useNamed(value, blank.name), { model.useSuggestion(at: place) }))
          }
          if let blank = blank(), model.savable(for: blank, at: place) != nil {
            actions.append((Words.current.margin.saveNamed(blank.name), { model.save(at: place) }))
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
        label: {
          guard let mark = now(), let blackout = mark.blackout else { return now()?.spokenName }
          return [mark.spokenName, model.text(under: blackout, on: page)].compactMap { $0 }.joined(separator: ", ")
        },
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
      blackout.paper != nil ? "Whited out" : "Blacked out"
    }
  }
}
