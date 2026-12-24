import Foundation
import Testing

@testable import desk_room

@Suite("What is said to the room")
struct VerbTests {
  private let files = ["Lease.pdf", "ID front.jpg", "ID back.jpg"].map { URL(filePath: "/desk/" + $0) }

  private func split(_ verb: Verb, _ words: String...) -> [String] {
    let (own, remark) = verb.split(words, files: files)
    return own + ["|", remark]
  }

  @Test("What belongs to it is told from what was said aloud")
  func remarks() {
    #expect(split(.tap, "10", "20", "there", "it is") == ["10", "20", "|", "there it is"])
    #expect(split(.look) == ["|", ""])
    #expect(split(.scroll, "down", "far", "where?") == ["down", "far", "|", "where?"])
    #expect(split(.scroll, "down", "where?") == ["down", "|", "where?"])
    #expect(split(.drag, "1", "2", "3", "4", "so") == ["1", "2", "3", "4", "|", "so"])
    #expect(split(.drag, "1", "2", "3", "4", "5", "6") == ["1", "2", "3", "4", "5", "6", "|", ""])
    #expect(split(.pick, "ID front", "id back.jpg", "both") == ["ID front", "id back.jpg", "|", "both"])
    #expect(split(.drop, "Lease.pdf", "300", "200", "in with it") == ["Lease.pdf", "300", "200", "|", "in with it"])
    #expect(split(.open, "Lease.pdf", "in", "margin.") == ["Lease.pdf", "in", "margin.", "|", ""])
    #expect(split(.leave, "that’s", "it") == ["|", "that’s it"])
  }

  @Test("Names are the same however they are written")
  @MainActor
  func names() {
    #expect(Question.isSame("Save a Copy…", "save a copy..."))
    #expect(Question.isSame(" Don’t ", "don't"))
    #expect(!Question.isSame("Save", "Send"))
  }

  @Test("Patience goes with the time, and is never more than it was")
  func patience() {
    var patience = Patience(400)
    let whole = patience.whole
    patience.goes(30, .nowhere)
    #expect(patience.left == whole - 30)
    patience.goes(30, .wrong)
    #expect(patience.left < whole - 60)
    let left = patience.left
    patience.goes(10, .well)
    #expect(patience.left == left - 3)
    for _ in 0..<100 { patience.goes(30, .somewhere) }
    #expect(patience.left == whole)
  }

  @Test("A hand misses and slips only as much as it is said to")
  func hands() {
    let sure = Visitor(shaky: 0, slips: 0)
    #expect(sure.landing(at: CGPoint(x: 5, y: 6)) == CGPoint(x: 5, y: 6))
    #expect(sure.typed("14 Alder Lane") == "14 Alder Lane")
    let words = String(repeating: "alder lane ", count: 200)
    #expect(Visitor(slips: 5).typed(words) != words)
  }
}
