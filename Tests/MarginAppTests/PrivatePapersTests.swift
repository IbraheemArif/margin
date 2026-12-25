import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// How much *Find private* misses and finds for nothing, on papers whose right answers were written down before.
/// `docs/TESTING.md` says how to read it and how to write new sums.
@Suite("Find private, on papers with known answers", .serialized)
struct PrivatePapersTests {
  private static let environment = ProcessInfo.processInfo.environment
  /// Every mistake goes there in words, one file for each paper.
  private static let folder =
    environment["PAPERS_REPORT_DIR"].map { URL(filePath: $0) }
    ?? URL.temporaryDirectory.appending(path: "margin-papers")

  /// Papers that lie elsewhere are only measured. No sums are kept of them.
  private static let elsewhere = environment["MARGIN_PAPERS"].map { URL(filePath: $0) }

  @Test("Nothing more is missed or found for nothing than before")
  func papers() async throws { try await judge(scans: false) }

  @Test("The same on scans, which the Mac has to read first", .enabled(if: Stress.isAsked))
  func stressScannedPapers() async throws { try await judge(scans: true) }

  private func judge(scans: Bool) async throws {
    let papers = Self.elsewhere ?? TestPaper.folder
    let names = try TestPaper.names(in: papers, areScans: scans)
    // Other papers needn't have scans.
    if scans, names.isEmpty, Self.elsewhere != nil { return }
    try #require(!names.isEmpty, "\(papers.path) has no papers")
    var judged: [PaperJudgement] = []
    for name in names {
      let paper = try TestPaper(name, in: papers)
      #expect(paper.lost.isEmpty, "\(name) doesn't have what its answers name: \(paper.lost)")
      judged.append(try await look(at: paper))
    }
    try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    for one in judged {
      try Data(PaperReport.mistakes(one).utf8).write(to: Self.folder.appending(path: "\(one.paper).md"))
    }
    print("\n\(PaperReport.tables(judged))\nEvery mistake in words: \(Self.folder.path)\n")
    guard Self.elsewhere == nil else { return }
    let before = try KnownSums(reading: KnownSums.file)
    var now = before
    now.take(judged)
    if Self.environment["WRITE_PAPER_SUMS"] != nil { return try now.data().write(to: KnownSums.file) }
    let worse = before.worse(judged)
    #expect(worse.isEmpty)
    if now != before {
      var here = KnownSums()
      here.take(judged)
      print("These sums aren't the ones in the file:\n\(String(decoding: try here.data(), as: UTF8.self))")
    }
  }

  /// Opens it and looks for what is private, as the window does.
  private func look(at paper: TestPaper) async throws -> PaperJudgement {
    let pages = Packet(try SourceFile(opening: paper.pdf)).pages
    #expect(pages.count == paper.letters.count)
    let start = ContinuousClock.now
    let found = try await PrivateFinder.details(
      in: pages, with: PDFKitReader(),
      onUnread: { unread in
        Issue.record("A page of \(paper.name) couldn't be read: \(unread)")
      })
    let time = start.duration(to: .now)
    return PaperJudgement(
      of: paper, found: found.places(on: pages.map(\.id)), on: pages.map(\.id),
      listed: found.count { $0.beginsOn && $0.kind.isUsuallyPrivate }, time: time)
  }

  // MARK: Whether the measurement can be believed

  /// Black areas over parts of a paper, as if they had been found.
  private func found(_ paper: TestPaper, as kind: PrivateKind, where isTaken: (TestPaper.Letter) -> Bool)
    -> [PrivatePlace]
  {
    paper.letters.enumerated().flatMap { page, letters in
      letters.filter { $0.counts && isTaken($0) }.map { letter in
        let area = letter.points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        return PrivatePlace(
          kind: kind, place: FoundPlace(page: Self.pages[page], areas: [area], text: String(letter.character)))
      }
    }
  }
  private static let pages = (0..<10).map { _ in UUID() }

  @Test("Whoever finds nothing misses all of it, and whoever finds just that makes no mistake")
  func nothingAndEverything() throws {
    let paper = try TestPaper("lease")
    let nothing = PaperJudgement(of: paper, found: [], on: Self.pages)
    #expect(nothing.missed.count == nothing.places.count && nothing.missedFirstNames.count == nothing.firstNames)
    #expect(nothing.forNothing.isEmpty && nothing.wrongKind.isEmpty && nothing.lines == 0)

    let right = PrivateKind.allCases.filter(\.isUsuallyPrivate).flatMap { kind in
      found(paper, as: kind) { letter in
        guard case .mustFind(let place) = letter.says else { return false }
        return PaperJudgement.kind(of: paper.places[place].kind) == kind
      }
    }
    let all = PaperJudgement(of: paper, found: right, on: Self.pages)
    #expect(all.missed.allSatisfy { PaperJudgement.kind(of: $0.place.kind)?.isUsuallyPrivate != true }, "\(all.missed)")
    #expect(all.missedFirstNames.isEmpty && all.forNothing.isEmpty && all.wrongKind.isEmpty, "\(all.forNothing)")
  }

  @Test("A name of which a part stays in sight is missed, and the part is said")
  func halfAName() throws {
    let paper = try TestPaper("will")
    let index = try #require(
      paper.places.firstIndex { !$0.isFirstNameAlone && $0.text.contains(" ") && $0.kind == "name" })
    let letters = paper.letters.joined().filter { $0.counts && $0.says == .mustFind(index) }
    let first = try #require(letters.first?.word)
    let half = PaperJudgement(
      of: paper, found: found(paper, as: .name) { $0.says == .mustFind(index) && $0.word == first }, on: Self.pages)
    let miss = try #require(half.missed.first { $0.isPartly })
    #expect(half.missed.count == half.places.count && half.missed.count(where: \.isPartly) == 1)
    #expect(!miss.readable.isEmpty && miss.place.text.hasSuffix(miss.readable) && miss.readable != miss.place.text)
  }

  @Test("Another kind is said, one that begins off covers nothing, and a trap and other words are for nothing")
  func kindsAndTraps() throws {
    let paper = try TestPaper("bank-statement")
    func isPrivate(_ letter: TestPaper.Letter) -> Bool { if case .mustFind = letter.says { true } else { false } }
    let emails = PaperJudgement(of: paper, found: found(paper, as: .email, where: isPrivate), on: Self.pages)
    #expect(emails.missed.isEmpty && emails.wrongKind.count == emails.places.count { $0.kind != "email" })
    let dates = PaperJudgement(of: paper, found: found(paper, as: .date, where: isPrivate), on: Self.pages)
    #expect(dates.missed.count == dates.places.count && dates.missed.allSatisfy { $0.offKinds == [.date] })

    func reasons(_ isTaken: (TestPaper.Letter) -> Bool) -> Set<String> {
      Set(
        PaperJudgement(of: paper, found: found(paper, as: .name, where: isTaken), on: Self.pages).forNothing.flatMap(
          \.why))
    }
    let trap = reasons { if case .trap("KIM LEE NAILS 0417", _) = $0.says { true } else { false } }
    #expect(trap.count == 1 && trap.first?.contains("KIM LEE NAILS 0417") == true, "\(trap)")
    let office = reasons { if case .off = $0.says { true } else { false } }
    #expect(!office.isEmpty && office.allSatisfy { $0.hasPrefix("begins off") }, "\(office)")
    let words = PaperJudgement(
      of: paper,
      found: [PrivatePlace(kind: .name, place: FoundPlace(page: Self.pages[0], areas: [.infinite], text: "all"))],
      on: Self.pages)
    #expect(words.forNothing.first?.why.contains { $0.hasPrefix("in none of the lists") } == true)
  }

  @Test(
    "A street with somebody's name is only wrong as a name, also where it is unclear, and private words stay private")
  func wrongAsOneKind() throws {
    let paper = try TestPaper("employment-letter")
    func reasons(_ kind: PrivateKind) -> [String] {
      let street = found(paper, as: kind) { $0.wrongAs["name"]?.contains("Ellis Street") == true }
      return PaperJudgement(of: paper, found: street, on: Self.pages).forNothing.flatMap(\.why)
    }
    #expect(Set(reasons(.name)).count == 1 && reasons(.name).first?.contains("Ellis Street") == true)
    #expect(reasons(.address).isEmpty && reasons(.phone).isEmpty)
    #expect(paper.letters.joined().allSatisfy { if case .mustFind = $0.says { $0.wrongAs.isEmpty } else { true } })
  }

  @Test("Worse sums are noticed paper by paper, and on an unknown macOS only if there are many more")
  func worseSums() throws {
    let paper = try TestPaper("w9")
    let nothing = PaperJudgement(of: paper, found: [], on: Self.pages)
    let some = PaperJudgement(
      of: paper,
      found: found(paper, as: .name) { letter in
        guard case .mustFind(let place) = letter.says else { return false }
        return paper.places[place].kind == "name"
      }, on: Self.pages)
    try #require(some.missed.count < nothing.missed.count)
    var known = KnownSums()
    #expect(!known.worse([nothing], on: "A").isEmpty, "nobody has measured it yet")
    known.take([some], on: "A")
    #expect(known.worse([some], on: "A").isEmpty)
    #expect(
      known.worse([nothing], on: "A") == ["w9, missed: \(nothing.missed.count) instead of \(some.missed.count)"])
    #expect(known.worse([some], on: "B").isEmpty && !known.worse([nothing], on: "B").isEmpty)
    // One that is better isn't a mistake.
    known.take([nothing], on: "A")
    #expect(known.worse([some], on: "A").isEmpty)
  }
}
