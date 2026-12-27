import AppKit
import DeskKit
import MarginApp
import MarginCore

/// A paper whose size is changed, and how it is made ready.
@MainActor
struct SeenPaper {
  let name: String
  let engines: @MainActor () -> Engines
  let file: () throws -> URL
  /// The one under the fingers, counted from 0.
  var page = 1
  /// How many pixels there are across a page that is only a picture.
  var most: CGFloat?
  var hasAllHands = false
  var prepare: @MainActor (Hand) -> Void = { _ in }

  /// - Parameters:
  ///   - folder: Where the made-up forms to try the app with are. They are copied, and never opened there.
  ///   - own: Other files, copied as well.
  static func all(_ files: SampleFiles, folder: URL?, own: [URL]) -> [SeenPaper] {
    let form: @MainActor () -> Engines = { .dense(DenseForm(12)) }
    func dense(_ name: String) -> () throws -> URL { { try files.add(Papers.denseForm(12), named: "\(name).pdf") } }
    func report(_ count: Int, _ name: String) -> () throws -> URL {
      { try files.add(Papers.report(count), named: "\(name).pdf") }
    }
    var all = [
      SeenPaper(name: "form", engines: form, file: dense("Form"), hasAllHands: true) { fill($0) },
      SeenPaper(name: "answered form", engines: form, file: dense("Answered")) { hand in
        fill(hand)
        answer(hand)
      },
      SeenPaper(name: "form on dark paper", engines: form, file: dense("Dark")) { hand in
        fill(hand)
        if !hand.choose("Dark Paper") { print("  there is no dark paper") }
      },
      SeenPaper(name: "print", engines: { .samples() }, file: report(60, "Report")),
      SeenPaper(name: "long print", engines: { .samples() }, file: report(1_000, "Long report"), page: 500),
      SeenPaper(name: "side by side", engines: { .samples() }, file: report(60, "Pairs"), page: 2) { hand in
        if !hand.choose("Two Pages Side by Side") { print("  the pages don't lie side by side") }
        hand.settle(0.5)
      },
      SeenPaper(
        name: "scan", engines: { .samples() }, file: { try files.add(ZoomPapers.scan(3), named: "Scan.pdf") },
        most: 2_550),
    ]
    let real = ["Tax refund form", "New patient"].compactMap { name in
      folder.map { $0.appending(path: "\(name).pdf") }
    }
    for source in real + own {
      let name = source.deletingPathExtension().lastPathComponent
      let copy = {
        // The samples have a paper with the name of one of them.
        let copies = files.folder.appending(path: "Copies")
        try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
        let file = copies.appending(path: "\(name).pdf")
        try FileManager.default.copyItem(at: source, to: file)
        return file
      }
      all.append(SeenPaper(name: name, engines: { .reading() }, file: copy) { fill($0) })
    }
    return all
  }

  /// Every second blank whose answer is known has it, and the others wait with their notes.
  private static func fill(_ hand: Hand) {
    let model = hand.model
    model.choose(.fill)
    func count() -> Int { model.packet.pages.reduce(0) { $0 + model.blanks(on: $1.id).count } }
    // Not every page of a real form has blanks. All of them were found once there are no more for a while.
    hand.wait(60) { count() > 0 }
    var (known, since) = (0, Date())
    hand.wait(60) {
      if count() != known { (known, since) = (count(), Date()) }
      return Date().timeIntervalSince(since) > 2
    }
    use(hand) { $0 % 2 == 0 }
  }

  private static func use(_ hand: Hand, _ isMeant: (Int) -> Bool) {
    let model = hand.model
    for page in model.packet.pages {
      let places = model.blanks(on: page.id).filter { blank in
        model.suggestion(for: blank, at: BlankPlace(page: page.id, blank: blank.id)) != nil
      }.map { BlankPlace(page: page.id, blank: $0.id) }
      for (number, place) in places.enumerated() where isMeant(number) { model.useSuggestion(at: place) }
    }
    hand.settle(1)
  }

  /// Words are written in most of the other lines as well, and a few still wait.
  private static func answer(_ hand: Hand) {
    use(hand) { _ in true }
    let model = hand.model
    for page in model.packet.pages {
      let written = page.marks.map(\.frame)
      for (number, blank) in model.blanks(on: page.id).enumerated()
      where number % 5 != 4 && !written.contains(where: { $0.intersects(blank.area) }) {
        let words = ["Nothing to add here", "Since the first of March 2019", "See the letter", "Yes, one of them"]
        let place = CGPoint(x: blank.area.minX + 2, y: blank.area.maxY - 2)
        model.add(Mark(.text(TextNote(words[number % 4], topLeft: place, width: 320))), to: page.id)
      }
    }
    model.select(nil)
    hand.settle(1)
  }
}
