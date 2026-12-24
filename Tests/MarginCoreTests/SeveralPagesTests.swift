import CoreGraphics
import Foundation
import Testing
import os

@testable import MarginCore

/// Copies are made and read back on several pages at once. Nobody may be able to tell from the copy.
struct SeveralPagesTests {
  let folder: TemporaryFolder
  init() throws { folder = try TemporaryFolder() }

  /// Reads each page's own number, and takes longer for the first ones, so that they are finished last.
  private struct SlowReader: WordReader {
    let left = OSAllocatedUnfairLock(initialState: 12)

    func words(in picture: FinishedPicture) -> [FoundWord] {
      let turn = left.withLock { left in
        left -= 1
        return max(left, 0)
      }
      usleep(UInt32(turn) * 8_000)
      return [FoundWord("Read", in: CGRect(x: 72, y: 697, width: 60, height: 14))]
    }
  }

  /// Print, a photo, and a page that is only a picture because it was whited out.
  private func pages(isBlack: Bool) throws -> [Page] {
    var packet = Packet(
      try folder.open(RawPDF.pages((1...14).map { "PAGE \($0) of Nora Ellis" }).data, as: "\(isBlack).pdf"))
    try packet.add(.whiteOut(CGRect(x: 300, y: 300, width: 50, height: 30), paper: .white), to: packet.pages[4].id)
    if isBlack {
      for page in packet.pages.prefix(9) {
        try packet.add(
          .blackout(CGRect(x: 71, y: 690, width: 50, height: 30), text: "PAGE"), to: page.id)
      }
    }
    return packet.pages
  }

  /// What the file says about when it was made, and the number that macOS works out from that.
  private func withoutDates(_ copy: Data) -> String {
    String(decoding: copy, as: Unicode.ASCII.self)
      .replacing(/\(D:[^)]*\)/, with: "").replacing(/\/ID \[[^\]]*\]/, with: "")
  }

  @Test(arguments: [true, false]) func theCopyIsTheSameWithAnyNumberOfThreads(isBlack: Bool) throws {
    let pages = try pages(isBlack: isBlack)
    let one = try Export.data(for: pages, searchableWith: SlowReader(), threads: 1)
    let request = LastLook.Request(pages: pages, isSearchable: true, hidden: .on(pages))
    func said(_ copy: Data, _ threads: Int) -> String {
      do { return "\(try LastLook.report(on: copy, for: request, threads: threads))" } catch { return "\(error)" }
    }
    for threads in [2, 5, 8] {
      let several = try Export.data(for: pages, searchableWith: SlowReader(), threads: threads)
      #expect(withoutDates(several) == withoutDates(one), "\(threads) threads")
      #expect(said(several, threads) == said(several, 1), "\(threads) threads")
    }
  }

  @Test("Many words are looked for in the bytes by several threads, and what is found is the same as by one")
  func manyWords() throws {
    let pages = try pages(isBlack: false)
    let file = CopyFile(try Export.data(for: pages))
    let words =
      (0..<400).map { $0 % 7 == 0 ? "PAGE \($0 / 7)" : "Word number \($0)" } + ["Nora Ellis", "Ellis of Nora"]
    // Those of the first three pages may be there once, because somebody left them.
    let contents = file.contentsOfPages
    let known = Dictionary(uniqueKeysWithValues: (1...3).map { ("PAGE \($0)", [contents[$0 - 1][0]: 1]) })
    let sought = words.map { SoughtWords($0, besides: known[$0] ?? [:]) }
    let one = file.says(sought)
    #expect(one.contains("PAGE 4") && one.contains("Nora Ellis") && !one.contains("PAGE 3") && !one.contains("PAGE 40"))
    for threads in [2, 5, 8] { #expect(try file.says(sought, threads: threads) == one, "\(threads) threads") }
    // One by one, as if there were no others.
    #expect(Set(sought.filter { !file.says([$0]).isEmpty }.map(\.words)) == one)
  }

  @Test func whatIsWrongIsSaidInTheOrderOfThePages() throws {
    let pages = try pages(isBlack: false)
    let other = Array(pages.reversed())
    let copy = try Export.data(for: pages)
    func findings(_ threads: Int) throws -> [CopyMismatch.Finding] {
      do {
        _ = try LastLook.report(on: copy, for: .init(pages: other, hidden: .on(other)), threads: threads)
        return []
      } catch let mismatch as CopyMismatch { return mismatch.findings }
    }
    let one = try findings(1)
    #expect(!one.isEmpty)
    for threads in [3, 8] { #expect(try findings(threads) == one) }
  }

  @Test func handsOverInOrderAndHoldsOnlyAFew() throws {
    let waiting = OSAllocatedUnfairLock(initialState: (now: 0, most: 0))
    var taken: [Int] = []
    try SeveralPages.each(of: 200, threads: 4) { _, index, _ -> Int in
      if index % 7 == 0 { usleep(3_000) }
      waiting.withLock { $0 = ($0.now + 1, max($0.most, $0.now + 1)) }
      return index * 2
    } take: { index, made in
      #expect(made == index * 2)
      taken.append(index)
      waiting.withLock { $0.now -= 1 }
    }
    #expect(taken == Array(0..<200))
    // Two for each thread, and the one that is being handed over.
    #expect(waiting.withLock { $0.most } <= 9)
  }

  /// The first page that fails is the one that is named, also if a later one failed before it.
  @Test func throwsWhatTheFirstPageThrew() {
    #expect(throws: Problem.pageFailed(3)) {
      try SeveralPages.each(of: 20, threads: 6) { _, index, _ in
        if index == 2 { usleep(30_000) }
        if index >= 2 { throw Problem.pageFailed(index + 1) }
      } take: { _, _ in
      }
    }
  }

  @Test func stopsWhileNobodyIsFinished() async throws {
    let isBegun = OSAllocatedUnfairLock(initialState: false)
    let task = Task.detached {
      try SeveralPages.each(of: 50, threads: 4) { _, _, isWanted in
        isBegun.withLock { $0 = true }
        // As long as somebody wants it, this never ends.
        while isWanted() { usleep(1_000) }
      } take: { _, _ in
      }
    }
    while !isBegun.withLock({ $0 }) { await Task.yield() }
    // Without that nobody would ever get here.
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}
