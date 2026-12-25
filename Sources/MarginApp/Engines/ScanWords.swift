import CoreGraphics
import FormReading
import Foundation
import MarginCore
import Vision
import os

/// The words on pages that are only pictures, read by the text recognition of macOS. Nothing leaves the Mac.
final class ScanWords: Sendable {
  static let shared = ScanWords()

  private struct Entry: Sendable {
    let look: Page.Look
    /// The look only knows its file by where it lies in memory, and another file can lie there later.
    let file: WeakFile?
    /// Nil if the page can be read without this.
    let words: [PageWord]?
    /// How far its lines rise to the right, in radians. Nil if it has none that say so.
    var lean: Double?

    func isFor(_ page: Page) -> Bool {
      look == page.look && (file == nil || file?.file != nil && file?.file === page.source?.file)
    }
  }

  private struct WeakFile: Sendable {
    weak let file: SourceFile?
  }

  /// A page that is read once, for everybody who asked for it.
  private struct Job: Sendable {
    let page: Page
    var isRunning = false
    var waiting: [UUID: CheckedContinuation<[PageWord], any Error>]

    func isFor(_ other: Page) -> Bool { page.look == other.look && page.source?.file === other.source?.file }
  }

  private struct State: Sendable {
    var known: [Entry] = []
    var jobs: [Job] = []
    var cancelled: Set<UUID> = []
  }

  /// Enough for a long scan. The words of a page are small, and reading it again takes a second.
  private static let most = 800
  private let state = OSAllocatedUnfairLock(initialState: State())
  /// One page after another, because two at once take as long. And not on the threads that Swift runs tasks on:
  /// recognition waits for those itself.
  private let queue = DispatchQueue(label: "ScanWords", qos: .userInitiated)

  /// Whether the words of a page have to be read from its picture.
  func isScan(_ page: Page) -> Bool {
    if let entry = entry(page) { return entry.words != nil }
    guard Self.looksUnread(page) else {
      keep(nil, of: page)
      return false
    }
    return true
  }

  /// Nil if the page isn't a scan, or wasn't read yet.
  func known(_ page: Page) -> [PageWord]? { entry(page)?.words }

  /// Nil if it wasn't read yet, or has no lines that say how it lies.
  func lean(of page: Page) -> Double? { entry(page).flatMap { $0.words == nil ? nil : $0.lean } }

  /// The page that was asked for last comes first. It is the one that somebody looks at.
  func words(on page: Page) async throws -> [PageWord] {
    if let words = known(page) { return words }
    let id = UUID()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { done in
        let isCancelled = state.withLock { state in
          if state.cancelled.remove(id) != nil { return true }
          var job = Job(page: page, waiting: [:])
          if let index = state.jobs.firstIndex(where: { $0.isFor(page) }) { job = state.jobs.remove(at: index) }
          job.waiting[id] = done
          state.jobs.append(job)
          return false
        }
        if isCancelled { return done.resume(throwing: CancellationError()) }
        queue.async { self.readNext() }
      }
    } onCancel: {
      let waiting = state.withLock { state -> CheckedContinuation<[PageWord], any Error>? in
        guard let index = state.jobs.firstIndex(where: { $0.waiting[id] != nil }) else {
          // It hasn't begun to wait.
          state.cancelled.insert(id)
          return nil
        }
        let done = state.jobs[index].waiting.removeValue(forKey: id)
        if state.jobs[index].waiting.isEmpty, !state.jobs[index].isRunning { state.jobs.remove(at: index) }
        return done
      }
      waiting?.resume(throwing: CancellationError())
    }
  }

  private func readNext() {
    let page = state.withLock { state -> Page? in
      guard let index = state.jobs.lastIndex(where: { !$0.isRunning }) else { return nil }
      state.jobs[index].isRunning = true
      return state.jobs[index].page
    }
    guard let page else { return }
    let result =
      known(page).map { .success($0) }
      ?? Result {
        let (words, lean) = try autoreleasepool { try Self.read(page) }
        keep(words, leaning: lean, of: page)
        return words
      }
    let waiting = state.withLock { state in
      state.jobs.firstIndex { $0.isRunning && $0.isFor(page) }.map { state.jobs.remove(at: $0).waiting } ?? [:]
    }
    for done in waiting.values { done.resume(with: result) }
  }

  private func entry(_ page: Page) -> Entry? {
    state.withLock { $0.known.first { $0.isFor(page) } }
  }

  private func keep(_ words: [PageWord]?, leaning lean: Double? = nil, of page: Page) {
    let entry = Entry(look: page.look, file: page.source.map { WeakFile(file: $0.file) }, words: words, lean: lean)
    state.withLock { state in
      // Nothing stays of a document that was closed.
      state.known.removeAll { $0.file != nil && $0.file?.file == nil || $0.isFor(page) }
      state.known.insert(entry, at: 0)
      if state.known.count > Self.most { state.known.removeLast() }
    }
  }

  // MARK: Reading

  /// Programs that scan often put a line of their own on the page, and that isn't what it says.
  private static let mostOfStamp = 160

  private static func looksUnread(_ page: Page) -> Bool {
    guard let (file, index) = page.source else { return true }
    return file.withPage(index) { content in
      let letters = (content.string ?? "").count { $0.isLetter || $0.isNumber }
      return letters == 0 || letters <= mostOfStamp && FormReader.isUnreadScan(content)
    } ?? false
  }

  /// Throws if the page couldn't be drawn, which is something else than a page without words. Nothing of that is
  /// remembered, so that the next one who asks has it read again.
  private static func read(_ page: Page) throws -> (words: [PageWord], lean: Double?) {
    let size = page.size
    // As sharp as a good scan, and no larger than recognition has a use for.
    let scale = min(3, 4_000 / max(size.width, size.height, 1))
    let (width, height) = (Int(size.width * scale), Int(size.height * scale))
    guard width > 0, height > 0,
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { throw PageNotRead() }
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: scale, y: scale)
    guard page.drawSheet(in: context), let picture = context.makeImage() else { throw PageNotRead() }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    try VNImageRequestHandler(cgImage: picture).perform([request])
    func onPage(_ box: CGRect) -> CGRect {
      CGRect(
        x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width,
        height: box.height * size.height)
    }
    // What it can hardly read is more often a stain than a word.
    let lines = (request.results ?? []).compactMap { line -> (area: CGRect, text: VNRecognizedText)? in
      guard let best = line.topCandidates(1).first, best.confidence >= 0.3 else { return nil }
      return (onPage(line.boundingBox), best)
    }
    let words = ReadingOrder.of(lines.map(\.area)).enumerated().flatMap { number, index in
      let text = lines[index].text
      return text.string.split(whereSeparator: \.isWhitespace).map { word -> PageWord in
        // One that can't say where it stands is somewhere on its line.
        let box = (try? text.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox
        return PageWord(
          String(word), in: box.map(onPage) ?? lines[index].area, line: number,
          style: .guessed(height: lines[index].area.height))
      }
    }
    // Short lines say little about how the page lies.
    let leans = Dictionary(grouping: words, by: \.line).values.compactMap { line -> Double? in
      guard line.count >= 3, let first = line.first?.area, let last = line.last?.area,
        last.maxX - first.minX > size.width * 0.25
      else { return nil }
      return atan2(last.midY - first.midY, last.midX - first.midX)
    }
    return (words.withSource(), Straightening.lean(of: picture, lines: leans))
  }
}

extension [PageWord] {
  /// Where each word begins, as if they were one long text with a space between each two.
  private var starts: [Int] {
    var count = 0
    return map { word in
      defer { count += word.text.utf16.count + 1 }
      return count
    }
  }

  /// The words with their places in the text that `places` looks through.
  func withSource(isInField: Bool = false) -> [PageWord] {
    zip(self, starts).map { word, start in
      var word = word
      word.source = SourceLetters(start..<start + word.text.utf16.count, isInField: isInField)
      return word
    }
  }

  /// Where something is said, as if the words were one long text with a space between each two.
  /// - Parameter ranges: Finds it in that text, in UTF-16 units.
  func places(on page: Page.ID, _ ranges: (String) -> [NSRange]) -> [FoundPlace] {
    let starts = starts
    let text = map(\.text).joined(separator: " ")
    return ranges(text).compactMap { found in
      guard let first = starts.lastIndex(where: { $0 <= found.location }),
        let last = starts.lastIndex(where: { $0 < found.upperBound }), first <= last
      else { return nil }
      var place = FoundPlace(
        page: page, areas: Array(self[first...last]).areasByLine, text: (text as NSString).substring(with: found))
      if place.areas.count > 1 { place.lines = lines(first...last, starts, of: found, in: text as NSString) }
      place.source = SourceLetters(found.location..<found.upperBound, isInField: self[first].isInField)
      place.before = self[Swift.max(first - 5, 0)..<first].map(\.text).joined(separator: " ")
      place.after = self[(last + 1)..<Swift.min(last + 9, self.count)].map(\.text).joined(separator: " ")
      return place
    }
  }

  /// The part of what was found that stands in each of its lines.
  private func lines(_ words: ClosedRange<Int>, _ starts: [Int], of found: NSRange, in text: NSString) -> [String] {
    var lines: [(line: Int, range: NSRange)] = []
    for index in words {
      let word = NSRange(location: starts[index], length: self[index].text.utf16.count)
      if let last = lines.last, last.line == self[index].line {
        lines[lines.count - 1].range = NSUnionRange(last.range, word)
      } else {
        lines.append((self[index].line, word))
      }
    }
    return lines.map { text.substring(with: NSIntersectionRange($0.range, found)) }
  }
}
