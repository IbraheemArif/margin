import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI
import SwiftUI

/// The walk through a form as it is seen at each kind of stop, and the margin of each with larger text.
///
///     swift run -c release desk-check walk <folder>
@MainActor
struct WalkPictures {
  let folder: URL
  private let snapshot: Snapshot
  private let files: SampleFiles

  init(folder: URL) throws {
    self.folder = folder
    snapshot = try Snapshot()
    files = try SampleFiles()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  func draw() throws {
    defer { files.delete() }
    for size in [CGSize(width: 1_280, height: 800), Measure.smallestWindow] { try draw(size) }
  }

  private func draw(_ size: CGSize) throws {
    let file = try files.add(Papers.application(), named: "Tenancy application.pdf")
    var engines = Engines.samples(hasSignature: true)
    engines.forms = ApplicationForm()
    let hand = Hand(engines: engines, size: size)
    defer { hand.close() }
    guard hand.open(file) else { return print("It didn’t open.") }
    let model = hand.model
    hand.wait(20) { !model.blanks(on: model.packet.pages[0].id).isEmpty }
    let name = "\(Int(size.width))"
    try take("\(name) 0 before", hand)
    hand.press(.enter)
    try take("\(name) 1 with a proposal", hand)
    hand.press(.enter)
    try take("\(name) 2 without one", hand)
    hand.type("Baker")
    try take("\(name) 3 typed", hand)
    hand.press(.enter)
    hand.type("555-0177")
    try take("\(name) 3 typed over a proposal", hand)
    hand.press(.enter)
    hand.type("14 Alder")
    try take("\(name) 3 typed over a long proposal", hand)
    hand.press(.enter)
    try take("\(name) 4 a question", hand)
    hand.key(" ", code: 49)
    try take("\(name) 4 a question with its tick", hand)
    while !model.isAtLastStop, hand.model.goingThrough != nil {
      hand.press(.enter)
      if !model.isAtLastStop { hand.type("x") }
    }
    try take("\(name) 5 the line to sign", hand)
    hand.pressInMargin("Sign")
    try take("\(name) 6 the end", hand)
  }

  private func take(_ name: String, _ hand: Hand) throws {
    hand.wait { !hand.desk.isMoving }
    hand.waitUntilSharp()
    hand.settle(0.6)
    try Snapshot.write(snapshot.picture(of: hand.window, scale: 1.25), to: folder.appending(path: name + ".png"))
    // The same margin by itself, for somebody who has the text of their Mac larger.
    let margin = hand.desk.margin
    let column = MarginSheet(paperTop: 0) {
      MarginColumn(
        head: margin.head, notes: margin.notes.filter { $0.anchor < 1_500 }, active: margin.active,
        scroll: max((margin.notes.first { $0.id == margin.active }?.anchor ?? 0) - 330, 0),
        isOnTheWay: hand.model.goingThrough != nil, onGo: { _ in }, onUse: { _ in }, onPutBack: { _ in })
    }
    .dynamicTypeSize(.accessibility1)
    .padding(.leading, 30)
    .background(Palette.paper.color)
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 342, height: 600), styleMask: .borderless, backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: column)
    Hand.putOutOfSight(window, size: CGSize(width: 342, height: 600))
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    try Snapshot.write(snapshot.picture(of: window, scale: 1.5), to: folder.appending(path: name + ", larger text.png"))
    window.close()
    print(name)
  }
}
