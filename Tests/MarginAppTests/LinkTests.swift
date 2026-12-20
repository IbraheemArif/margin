import AppKit
import DeskKit
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  /// Three pages. The first one leads to the third, to the web, and to a file on this Mac.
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

      // VoiceOver finds them too, and goes there in the same way.
      let spoken = (hand.desk.accessibility.elements[0].accessibilityChildren() ?? [])
        .compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .link }
      #expect(spoken.map { $0.accessibilityLabel() } == ["Page 3", "example.com"])
      #expect(spoken.first?.accessibilityPerformPress() == true)
      #expect(hand.wait { hand.model.currentPage == third.id })
      hand.model.endMessage(nil)

      hand.model.go(to: first.id)
      hand.settle(0.5)
      hand.click(hand.onPage(0, 150, 792 - 610))
      #expect(hand.wait { hand.model.currentPage == third.id })
      #expect(hand.model.message?.title == "This is page 3.")
      hand.model.endMessage(.action)
      #expect(hand.wait { hand.model.currentPage == first.id })

      hand.settle(0.5)
      hand.click(hand.onPage(0, 150, 792 - 510))
      #expect(hand.model.message?.title == "Open this link in your browser?")
      #expect(hand.model.message?.detail == "https://example.com/bakery")
    }
  }
}
