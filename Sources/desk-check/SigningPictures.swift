import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI
import PrivateStore
import SwiftUI

// Signing: who signs here, the pad, what is kept, and a signature beside no line that was found.

extension Pictures {
  private static let sizes = [("", Measure.openingWindow), ("-small", Measure.smallestWindow)]

  func drawSigning() throws {
    for (ending, size) in Self.sizes {
      try draw("signing-who-one\(ending)") { try who($0, size, kept: 1) }
      try draw("signing-who-three\(ending)") { try who($0, size, kept: 3) }
      try draw("signing-who-tenants\(ending)") { try tenants($0, size) }
      try draw("signing-who-lit\(ending)") { try who($0, size, kept: 3, isLit: true) }
      try draw("signing-who-many\(ending)") { try who($0, size, kept: 7) }
      try draw("signing-pad-empty\(ending)") { try pad($0, size) }
      try draw("signing-pad-written\(ending)") { try pad($0, size, isWritten: true) }
      try draw("signing-pad-another\(ending)") { try pad($0, size, kept: 3, isWritten: true) }
      try draw("signing-delete\(ending)") { try pad($0, size, kept: 3, deletes: true) }
      try draw("signing-free\(ending)") { try free($0, size) }
    }
    try draw("signing-settings", keptInSettings)
    try draw("signing-larger", larger)
  }

  /// Other names than the first one, each as if another hand had written it.
  private static func names(_ count: Int) -> [StoredSignature] {
    let strokes = Writing.signature.strokes
    let all = [strokes, Array(strokes.suffix(3)), Array(strokes.prefix(5))] + (1...4).map { Array(strokes.prefix($0)) }
    return all.prefix(count).map { StoredSignature(strokes: $0) }
  }

  private func open(_ paper: Data, _ size: CGSize, kept: Int, lines: Int = 4) throws -> Hand {
    let hand = Hand(engines: .real(Keeper(WorkInMemory(details: [:], signatures: Self.names(kept)))), size: size)
    let file = files.folder.appending(path: "Rental agreement.pdf")
    try paper.write(to: file)
    hand.open(file)
    hand.model.choose(.fill)
    if lines > 0 { hand.wait(60) { hand.model.placesToSign.count == lines } } else { hand.settle(1) }
    hand.settle(0.3)
    return hand
  }

  private func who(_ name: String, _ size: CGSize, kept: Int, isLit: Bool = false) throws {
    let hand = try open(Papers.flatmates(), size, kept: kept)
    hand.model.sign(.blank(hand.model.placesToSign[0]))
    hand.press(.escape)
    hand.settle(0.3)
    hand.model.sign(.blank(hand.model.placesToSign[1]))
    hand.settle(0.7)
    if isLit { hand.press(.down) }
    hand.settle(0.4)
    try take(name, hand)
    hand.close()
  }

  /// The second of three tenants on one page.
  private func tenants(_ name: String, _ size: CGSize) throws {
    let hand = try open(Papers.threeTenants(), size, kept: 2, lines: 5)
    hand.model.sign(.blank(hand.model.placesToSign[2]))
    hand.press(.escape)
    hand.settle(0.3)
    hand.model.sign(.blank(hand.model.placesToSign[3]))
    hand.settle(1)
    try take(name, hand)
    hand.close()
  }

  private func pad(
    _ name: String, _ size: CGSize, kept: Int = 0, isWritten: Bool = false, deletes: Bool = false
  ) throws {
    let hand = try open(Papers.flatmates(), size, kept: kept)
    if kept == 0 { hand.model.sign(.blank(hand.model.placesToSign[2])) } else { hand.choose("Choose a Signature…") }
    hand.settle(0.6)
    if isWritten { hand.write() }
    if deletes {
      hand.press("Delete, Signature 2")
      hand.settle(0.5)
    }
    try take(name, hand)
    hand.close()
  }

  /// On a rule that nothing names, close under a sentence: as it was until now, and as it is.
  private func free(_ name: String, _ size: CGSize) throws {
    for isBefore in [true, false] {
      let hand = try open(Papers.loneRule(), size, kept: 1, lines: 0)
      let page = hand.model.packet.pages[0]
      let point = CGPoint(x: 90, y: page.size.height - 268)
      if isBefore, let written = hand.model.signatureInUse {
        hand.model.add(Mark.signature(written, on: point, height: 40, width: 180), to: page.id)
      } else {
        hand.model.sign(.point(point, page: page.id))
      }
      hand.settle(0.6)
      try take(name + (isBefore ? "-before" : "-after"), hand)
      hand.close()
    }
  }

  private func keptInSettings(_ name: String) throws {
    let keeper = Keeper(WorkInMemory(details: [:], signatures: Self.names(3)))
    let engines = Engines.real(keeper)
    let person = Person(engines.keeper)
    Task { await person.load() }
    let settings = SettingsWindow(engines: engines, person: person, windows: Windows(engines: engines, person: person))
    let window = settings.make()
    window.alphaValue = 0
    window.orderFrontRegardless()
    settings.state.section = .signatures
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    try Snapshot.write(
      Snapshot.framed(snapshot.picture(of: window), window), to: folder.appending(path: name + ".png"))
    print(name)
    window.close()
  }

  /// The two sheets with the largest text there is, in the smallest window.
  private func larger(_ name: String) throws {
    let kept = Self.names(3).map { KeptSignature(id: $0.id.uuidString, strokes: $0.strokes) }
    let places = [
      [Words.SignedPlace(name: "Nora Ellis", pages: [1])], [], [Words.SignedPlace(name: "Tenant", pages: [2, 4])],
    ]
    let question = WhoSignsQuestion(
      reason: Words.current.signature.lineIsFor("Tenant", "Landlord"),
      choices: zip(kept, places).map { SignatureChoice(signature: $0, places: $1) }, isSomebodyNew: false,
      onChoose: { _ in }, onDraw: {}, onClose: {})
    let pad = SignaturePad(
      ink: Writing.signature.strokes, kept: kept, goal: .line(page: 2), onKeep: { _ in }, onClose: {})
    for (ending, sheet) in [
      ("-who", SignatureSheet(question: question, pad: pad)), ("-pad", SignatureSheet(question: nil, pad: pad)),
    ] {
      for (contrast, more) in [("", false), ("-contrast", true)] {
        let window = NSWindow(
          contentRect: CGRect(origin: .zero, size: Measure.smallestWindow), styleMask: .borderless, backing: .buffered,
          defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(
          rootView: ZStack {
            Palette.desk.color
            sheet
          }.environment(\.themeOverride, Theme(increasesContrast: more, textScale: 1.45)))
        window.contentView?.wantsLayer = true
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        try Snapshot.write(
          snapshot.picture(of: window), to: folder.appending(path: name + ending + contrast + ".png"))
        print(name + ending + contrast)
        window.close()
      }
    }
  }
}
