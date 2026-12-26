import AppKit
import DeskKit
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  /// Three pages. The first one leads to the third, to the web, to a file on this Mac, and to a host behind a name.
  private func paperWithLinks() throws -> URL {
    let document = PDFDocument()
    for index in 0..<3 { document.insert(PDFPage(), at: index) }
    let (first, third) = (try #require(document.page(at: 0)), try #require(document.page(at: 2)))
    func add(_ y: CGFloat, _ action: PDFAction) {
      let note = PDFAnnotation(
        bounds: CGRect(x: 100, y: y, width: 200, height: 20), forType: .link, withProperties: nil)
      note.action = action
      first.addAnnotation(note)
    }
    add(600, PDFActionGoTo(destination: PDFDestination(page: third, at: CGPoint(x: 0, y: 700))))
    add(500, PDFActionURL(url: try #require(URL(string: "https://example.com/bakery"))))
    add(400, PDFActionURL(url: URL(fileURLWithPath: "/System/Applications/Calculator.app")))
    let end = String(repeating: "a", count: 400)
    add(300, PDFActionURL(url: try #require(URL(string: "https://www.mybank.example:\(end)@evil.example/login"))))
    add(200, PDFActionURL(url: try #require(URL(string: "https://evil.example/\(end)"))))
    let file = FileManager.default.temporaryDirectory.appending(path: "links-\(UUID().uuidString).pdf")
    try #require(document.write(to: file))
    return file
  }

  @Test("A link leads to its page and back, asks before the web, and never opens anything on this Mac")
  func links() async throws {
    try await Desk.onRunLoop {
      let file = try paperWithLinks()
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand()
      defer { hand.close() }
      #expect(hand.open(file))
      let (first, third) = (hand.model.packet.pages[0], hand.model.packet.pages[2])
      #expect(hand.wait { hand.model.links.link(at: CGPoint(x: 150, y: 610), on: first) != nil })
      #expect(hand.model.links.link(at: CGPoint(x: 150, y: 410), on: first) == nil, "a link to an app")
      #expect(
        hand.model.links.link(at: CGPoint(x: 150, y: 310), on: first) == nil, "a user name that looks like a host")

      // VoiceOver finds them too, and goes there in the same way.
      let spoken = (hand.desk.accessibility.elements[0].accessibilityChildren() ?? [])
        .compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .link }
      #expect(spoken.map { $0.accessibilityLabel() } == ["Page 3", "example.com", "evil.example"])
      #expect(spoken.first?.accessibilityPerformPress() == true)
      #expect(hand.wait { hand.model.currentPage == third.id })
      hand.model.messages.endShown(nil)

      hand.model.go(to: first.id)
      hand.settle(0.5)
      hand.click(hand.onPage(0, 150, 792 - 610))
      #expect(hand.wait { hand.model.currentPage == third.id })
      #expect(hand.model.message?.title == "This is page 3.")
      hand.model.messages.endShown(.action)
      #expect(hand.wait { hand.model.currentPage == first.id })

      hand.settle(0.5)
      hand.click(hand.onPage(0, 150, 792 - 510))
      #expect(hand.model.message?.title == "Open example.com in your browser?")
      #expect(hand.model.message?.detail == "https://example.com/bakery")
      hand.model.messages.endShown(nil)

      let long = try #require(hand.model.links.link(at: CGPoint(x: 150, y: 210), on: first))
      hand.model.follow(long, on: first)
      #expect(hand.model.message?.title == "Open evil.example in your browser?")
      let detail = try #require(hand.model.message?.detail)
      #expect(detail.hasPrefix("https://evil.example/aaa") && detail.hasSuffix("a…") && detail.count == 301)
    }
  }
  @Test("VoiceOver doesn't say what a link is about once that is black")
  func coveredLink() async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let paper = try CoverDesk.pdf([[("Write to nora@mail.example or call us", 72, 700), ("Our page", 72, 600)]])
      let document = try #require(PDFDocument(data: paper))
      for (y, width, address) in [(698.0, 158.0, "mailto:nora@mail.example"), (598, 60, "https://example.com/us")] {
        let note = PDFAnnotation(
          bounds: CGRect(x: y == 698 ? 118 : 70, y: y, width: y == 698 ? 104 : width, height: 14), forType: .link,
          withProperties: nil)
        note.action = PDFActionURL(url: try #require(URL(string: address)))
        document.page(at: 0)?.addAnnotation(note)
      }
      try #require(hand.open(desk.files.add(try #require(document.dataRepresentation()), named: "Links.pdf")))
      @MainActor func links() -> [String?] {
        (hand.desk.accessibility.elements[0].accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
          .filter { $0.accessibilityRole() == .link }.map { $0.accessibilityLabel() }
      }
      #expect(hand.wait { !hand.desk.wordsAreMissing && links() == ["nora@mail.example", "Our page"] }, "\(links())")
      let page = desk.pages[0]
      let word = try #require(desk.model.texts.words(on: page).first { $0.text.contains("@") }).area
      // Only the end of it, which is enough: the rest says who it is.
      desk.model.blackOut(
        [Cover(area: CGRect(x: word.maxX - 20, y: word.minY, width: 20, height: word.height))], on: page.id)
      hand.settle(0.3)
      #expect(!links().contains { $0?.contains("nora") == true } && links().contains("Our page"), "\(links())")
      desk.model.blackOut([Cover(area: Cover.over(word, text: nil).area)], on: desk.pages[0].id)
      hand.settle(0.3)
      #expect(links() == ["Our page"], "\(links())")
    }
  }

  /// Such as one that is only a strip under its words.
  @Test("VoiceOver doesn't say an address either if nobody knows which words a link that is partly black belongs to")
  func coveredLinkWithoutWords() async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let paper = try CoverDesk.pdf([[("Write to nora@mail.example or call us", 72, 700)]])
      let document = try #require(PDFDocument(data: paper))
      let note = PDFAnnotation(
        bounds: CGRect(x: 118, y: 690, width: 104, height: 8), forType: .link, withProperties: nil)
      note.action = PDFActionURL(url: try #require(URL(string: "mailto:nora@mail.example")))
      document.page(at: 0)?.addAnnotation(note)
      try #require(hand.open(desk.files.add(try #require(document.dataRepresentation()), named: "Links.pdf")))
      @MainActor func links() -> [String?] {
        (hand.desk.accessibility.elements[0].accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
          .filter { $0.accessibilityRole() == .link }.map { $0.accessibilityLabel() }
      }
      #expect(hand.wait { links().first??.contains("nora") == true }, "\(links())")
      desk.model.blackOut([Cover(area: CGRect(x: 118, y: 690, width: 45, height: 22))], on: desk.pages[0].id)
      hand.settle(0.3)
      #expect(!links().contains { $0?.contains("nora") == true }, "\(links())")
    }
  }
}

@Suite("Where a link leads")
struct LinkGoalTests {
  @Test(
    "Its host can't be taken for another one",
    arguments: [
      ("https://example.com/bakery", "example.com"), ("http://EXAMPLE.com:8080/", "EXAMPLE.com"),
      ("https://bücher.example/a", "xn--bcher-kva.example"), ("https://b%C3%BCcher.example/", "xn--bcher-kva.example"),
      // All of it is Cyrillic.
      ("https://аррӏе.com/", "xn--80ak6aa92e.com"),
      ("https://bank.example%2F.evil.example/", "bank.example%2F.evil.example"),
      ("mailto:nora@example.com?subject=Bread", "nora@example.com"),
    ])
  func goal(address: String, shown: String) throws {
    #expect(try #require(URL(string: address)).goal == shown)
  }

  @Test("Of a very long host the end is shown, which says whose it is")
  func longHost() throws {
    let host = "www.mybank.example." + String(repeating: "a.", count: 100) + "evil.example"
    let goal = try #require(URL(string: "https://\(host)/")).goal
    #expect(goal.hasPrefix("…") && goal.hasSuffix(".evil.example") && goal.count == 101)
  }
}
