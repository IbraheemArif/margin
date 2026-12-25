import AppKit
import Foundation
import SwiftUI
import Testing

@testable import MarginUI

/// Every thing has one name, and is written in one way.
@Suite("Every word there is")
struct EveryWordTests {
  /// The lines of code of every file that has something in it that people read, without what only we read.
  private static func lines() throws -> [(place: String, line: String)] {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardized
    let words = sources.appending(path: "MarginUI/Words")
    let files =
      try FileManager.default.contentsOfDirectory(at: words, includingPropertiesForKeys: nil)
      + [
        "MarginCore/Problem.swift", "MarginCore/LastLook.swift", "PrivateStore/StoreProblem.swift",
        "MarginApp/App/MainMenu.swift", "MarginApp/Desk/DeskMenu.swift", "MarginApp/Document/PageLabels.swift",
        "MarginApp/Sending/Sending.swift",
      ].map { sources.appending(path: $0) }
    return try files.filter { $0.pathExtension == "swift" }.flatMap { file in
      try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated().filter { !$1.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .map { ("\(file.lastPathComponent):\($0 + 1)", String($1)) }
    }
  }

  @Test("No apostrophe is straight, and no quotation mark")
  func apostrophes() throws {
    let lines = try Self.lines()
    #expect(lines.count > 2_500)
    for (place, line) in lines {
      #expect(!line.contains("'") && !line.contains("\\\""), "\(place): \(line)")
    }
  }

  @Test("Words that a thing was called by before don't come back")
  func retired() throws {
    let old = [
      "(?i)carry on", "\"Go on with", "(?i)bring my marks", "(?i)not saved on this mac", "(?i)\\blies? crooked",
      "(?i)\\bcover (it|them)\\b", "(?i)\\b(hold|held|holding)\\b.*\\bback\\b", "(?i)edit words", "(?i)saved things",
      "\"Choose Pages", "(?i)use original", "(?i)show whole page", "(?i)the same is written", "\"Put it back\"",
      "(?i)saved (details|signatures)\\b", "(?i)highlights and comments", "\"Further down, ", "(?i)\\bslip\\b",
      "(?i)\\btray\\b", "(?i)things are different", "(?i)choose each time",
    ]
    for (place, line) in try Self.lines() {
      // Only between quotation marks. The names in the code are no words that anybody reads.
      let said = line.matches(of: /"(?:[^"\\]|\\.)*"/).map { String(line[$0.range]) }
      for text in said {
        for words in old {
          #expect(text.range(of: words, options: .regularExpression) == nil, "\(place): \(text) is \(words)")
        }
      }
    }
  }

  @Test("A document, a file and a folder are in quotation marks wherever they are named")
  func names() {
    let words = Words.english
    let (finished, keeping) = (words.finished, words.keeping)
    let gone = Words.Gone.adding("Lease", 2)
    let said: [String] = [
      words.empty.opening("Lease"), words.pages.adding(["Lease"]), words.pages.notAdded(["Lease"]),
      words.pages.notAddedBecause(["Lease"], "It’s locked."), words.settings.forgetNamed("Lease"),
      words.settings.forgetQuestion("Lease"), finished.saveIn("Lease"), finished.savedIn("Lease"),
      finished.called("Lease"), finished.gone("Lease").title, finished.closed("Lease").title, finished.place("Lease"),
      finished.intoFolderMeans("Lease"), finished.stays("Lease"), words.standing.showFolder("Lease"),
      words.comparing.from("Lease"), words.comparing.noneDetail("Lease"), words.comparing.failed("Lease"),
      words.look.saved("Lease"), words.look.nameNotSaved("Lease"), words.look.nameSays(["Lease"]),
      words.look.nameStillSays(["Lease"]), words.look.alsoWrittenMessage("Lease", [2]),
      words.look.alsoWrittenPart("Lease", [2]), words.picking.saved("Lease"), words.picking.sent("Lease"),
      words.splitting.inFolder("Lease"), words.splitting.someAreThere(["Part 1"], "Lease"),
      words.splitting.someAreThere(["Lease"], "Parts"), keeping.missing("Lease").title,
      keeping.questions.broughtWithoutFiles(["Lease"], 1).title, words.elsewhere.onPage(["Lease"], 2),
      words.elsewhere.inPlaces(["Lease"], 4), words.menus.lookUp("Lease"), words.reverting.goes(gone),
    ]
    for text in said { #expect(text.contains("“Lease”"), "\(text)") }
  }

  @Test("One to ten are words, and everything from eleven on is digits")
  func numbers() {
    let words = Words.english
    #expect(Words.spelled(1) == "one" && Words.spelled(10, capital: true) == "Ten" && Words.spelled(11) == "11")
    #expect(words.margin.leftToFill(10) == "Ten left to fill" && words.margin.leftToFill(11) == "11 left to fill")
    #expect(words.margin.heldAndFound(12, 0) == "12 areas are black. Read it again.")
    #expect(words.again.made(.init(answers: 3, blackouts: 11)) == "Three answers, 11 areas blacked out")
    #expect(words.comparing.found(1) == "One difference." && words.comparing.found(3) == "Three differences.")
    #expect(words.reverting.goes(.adding("Lease", 2)) == "Your two pages from “Lease” go. You can undo this.")
  }

  @Test("A number on a button says of what it is one, and for a single thing the button leads there")
  func buttons() {
    let words = Words.english
    #expect(words.margin.goThrough(5) == "Go through 5 blanks" && words.margin.goThrough(1) == "Go to it")
    #expect(words.hiding.hide(13) == "Black out 13 details" && words.labels.add(3) == "Add to 3 pages")
  }

  @Test("The name of a thing has no full stop, and what is said to somebody has one")
  func headings() {
    let (words, help) = (Words.english, Words.english.help)
    let names = [help.tools, help.pages, help.margin, help.sending, help.keys].map(\.title)
    for title in names + [words.details.title, words.hiding.title] { #expect(!title.hasSuffix("."), "\(title)") }
    for title in [words.look.title, words.signature.title, words.password.title, words.goToPage.title] {
      #expect(title.hasSuffix("."), "\(title)")
    }
  }

  @MainActor
  @Test("The wide button of the head has room for up to 99 blanks in the narrow margin, also with the largest text")
  func roomForBlanks() {
    let room = Measure.margin - Measure.noteLeading - (Measure.noteCross - Measure.press / 2) - Measure.noteTrailing
    for scale in [1, 1.1, 1.2, 1.3, 1.45] {
      for count in [1, 2, 30, 99] {
        let button = MarginButton(Words.english.margin.goThrough(count), kind: .deep, size: .large) {}
        let view = NSHostingView(rootView: button.environment(\.themeOverride, Theme(textScale: scale)))
        let width = view.fittingSize.width
        #expect(width <= room, "\(count) at \(scale): \(width) in \(room)")
      }
    }
  }
}

extension Words.Gone {
  fileprivate static func adding(_ name: String, _ count: Int) -> Words.Gone {
    var gone = Words.Gone()
    gone.added = [(name, count)]
    return gone
  }
}
