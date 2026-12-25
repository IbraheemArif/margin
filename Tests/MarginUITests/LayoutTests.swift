import AppKit
import Testing

@testable import MarginUI

@Suite("Pages, zoom, empty window and words")
struct LayoutTests {
  let strip = PageStripLayout(heights: [100, 60, 100, 100], spacing: 18)

  @Test("Pages lie eighteen apart")
  func tops() {
    #expect(strip.tops == [0, 118, 196, 314])
    #expect(strip.total == 414)
    #expect(PageStripLayout(heights: [], spacing: 18).total == 0)
  }

  @Test("The others close up behind a page in hand and open where it will land")
  func offsets() {
    // The first page is carried to the gap after the next two.
    let offsets = strip.offsets(lifted: [0], gap: 2, room: 100)
    #expect(offsets == [0, -118, -118, 0])
    #expect(strip.gapTop(lifted: [0], gap: 2) == 196)
    // Where it came from, nothing seems to move.
    #expect(strip.offsets(lifted: [1], gap: 1, room: 60) == [0, 0, 0, 0])
  }

  @Test("Files from outside only open a gap")
  func incoming() {
    #expect(strip.offsets(lifted: [], gap: 1, room: 100) == [0, 118, 118, 118])
    #expect(strip.offsets(lifted: [], gap: 0, room: nil) == [0, 0, 0, 0])
  }

  @Test("The gap changes when the middle of a page is passed")
  func gap() {
    #expect(strip.gap(at: -20, lifted: []) == 0)
    #expect(strip.gap(at: 49, lifted: []) == 0)
    #expect(strip.gap(at: 51, lifted: []) == 1)
    #expect(strip.gap(at: 1000, lifted: []) == 4)
    #expect(strip.gap(at: 1000, lifted: [1, 2]) == 2)
  }

  @Test("Carried pages land together and in order")
  func order() {
    #expect(PageStripLayout.order(count: 5, moving: [0, 3], to: 2) == [1, 2, 0, 3, 4])
    #expect(PageStripLayout.order(count: 3, moving: [2], to: 0) == [2, 0, 1])
    #expect(PageStripLayout.order(count: 3, moving: [1], to: 99) == [0, 2, 1])
  }

  @Test(
    "Pages are named the way one would say them",
    arguments: [
      ([2], "page 2"), ([2, 3], "pages 2 and 3"), ([1, 3, 5], "pages 1, 3 and 5"), ([2, 3, 4, 5], "pages 2 to 5"),
      ([1, 2, 4, 5, 7, 8, 9, 11], "8 pages"),
    ])
  func pageNames(pages: [Int], name: String) {
    let words = Words.english.look
    #expect(words.alsoWrittenMessage("X", pages).hasPrefix("“X” is blacked out, but \(name) still say"))
    let parts = name.replacingOccurrences(of: "page", with: "part")
    #expect(Words.english.splitting.stillSays(pages) == "A word you blacked out can still be read in \(parts).")
  }

  @Test(
    "A PDF of some pages has their numbers in its name, as short as they go",
    arguments: [
      ([], "Lease"), ([2], "Lease, page 2"), ([1, 2, 3], "Lease, pages 1–3"),
      ([7, 1, 9, 3, 8], "Lease, pages 1, 3, 7–9"),
      ([1, 3, 5, 7, 9, 11, 13], "Lease, 7 pages"),
    ])
  func namesOfParts(pages: [Int], name: String) { #expect(Words.english.look.part("Lease", pages) == name) }

  @Test("Keys are read in words")
  func keys() {
    let spoken = Words.english.help.spoken
    #expect(spoken("⌥⌘[") == "Option Command Left Bracket" && spoken("Esc") == "Esc")
    #expect(spoken("⇧ drag") == "Shift drag" && spoken("Double click") == "Double click")
    #expect(spoken("⌘0") == "Command 0" && spoken("⌥⇧ ← →") == "Option Shift Left Arrow Right Arrow")
  }

  @Test("Pages are chosen with Command and Shift, and a click alone lets go of them")
  func selection() {
    let order = ["a", "b", "c", "d"]
    func click(_ id: String, _ click: PageSelection.Click, _ selection: Set<String>, _ anchor: String?) -> Set<String> {
      PageSelection.clicked(id, click, in: order, selection: selection, anchor: anchor)
    }
    #expect(click("b", .plain, ["a", "c"], "a").isEmpty)
    #expect(click("b", .toggle, ["a"], "a") == ["a", "b"])
    #expect(click("a", .toggle, ["a", "b"], "a") == ["b"])
    // The first one joins the page that is open.
    #expect(click("c", .toggle, [], "a") == ["a", "c"])
    #expect(click("a", .toggle, [], "a") == ["a"])
    #expect(click("d", .extend, ["b"], "b") == ["b", "c", "d"])
    #expect(click("a", .extend, ["c"], "c") == ["a", "b", "c"])
    #expect(click("a", .extend, [], nil) == ["a"])
  }

  @MainActor
  @Test("A list scrolls faster nearer its edge, and not at all in the middle")
  func edges() {
    #expect(EdgeScroller.speed(at: 300, height: 600) == 0)
    #expect(EdgeScroller.speed(at: 10, height: 600) < EdgeScroller.speed(at: 40, height: 600))
    #expect(EdgeScroller.speed(at: 590, height: 600) > 0)
  }

  @MainActor
  @Test("While something is held, it hears of everything that scrolls the list, and afterwards of nothing")
  func wheelWhileHeld() {
    let list = NSScrollView(frame: CGRect(x: 0, y: 0, width: 132, height: 600))
    let pages = NSView(frame: CGRect(x: 0, y: 0, width: 132, height: 4_000))
    list.documentView = pages
    let scroller = EdgeScroller()
    scroller.view = pages
    var moves = 0
    scroller.follow(300, height: 600) { moves += 1 }
    list.contentView.scroll(to: CGPoint(x: 0, y: 500))
    #expect(moves == 1 && scroller.offset == 500)
    scroller.stop()
    list.contentView.scroll(to: CGPoint(x: 0, y: 700))
    #expect(moves == 1)
  }

  @Test("Typed zoom is read the way people write it")
  func typedZoom() {
    #expect(ZoomScale.typed("150") == 1.5)
    #expect(ZoomScale.typed(" 150 % ") == 1.5)
    #expect(ZoomScale.typed("87,5") == 0.875)
    #expect(ZoomScale.typed("99999") == 8)
    #expect(ZoomScale.typed("1") == 0.25)
    for text in ["", "big", "0", "-50", "1.2.3", "nan", "inf"] { #expect(ZoomScale.typed(text) == nil) }
  }

  @Test("Zoom steps and drags stay within bounds")
  func zoomSteps() {
    #expect(ZoomScale.stepped(1.13, up: true) == 1.25)
    #expect(ZoomScale.stepped(1.13, up: false) == 1)
    #expect(ZoomScale.stepped(0.9999, up: true) == 1.25)
    #expect(ZoomScale.stepped(8, up: true) == 8)
    #expect(ZoomScale.stepped(0.25, up: false) == 0.25)
    #expect(ZoomScale.dragged(from: 1, by: 180) == 2)
    #expect(ZoomScale.dragged(from: 1, by: -5000) == 0.25)
    #expect(ZoomScale.percent(1.127) == "113%")
  }

  @Test("The folder keeps some of the desk round it, and is larger in a large window")
  func folder() {
    func folder(_ width: CGFloat, _ height: CGFloat) -> FolderLayout {
      FolderLayout(in: CGSize(width: width, height: height - Measure.bar))
    }
    #expect(folder(1440, 900).frame.size == CGSize(width: 1040, height: 640) && !folder(1440, 900).isLarge)
    #expect(folder(2505, 1303).frame.size == CGSize(width: 1560, height: 920) && folder(2505, 1303).isLarge)
    for (width, height) in [(900.0, 600.0), (900, 1200), (1440, 900), (1749, 979), (1750, 980), (2505, 1303)] {
      let layout = folder(width, height)
      let room = CGRect(x: 0, y: 0, width: width, height: height - Measure.bar)
      #expect(room.insetBy(dx: 28, dy: 28).contains(layout.frame), "\(layout.frame) in \(width)")
      #expect(abs(layout.frame.midX - width / 2) <= 1 && layout.headline > 0.6 && layout.padding >= 36)
    }
  }

  @Test("Pages that stay lie one under the other, each in its own shape, with room for the tilt")
  func staying() {
    let size = PagesSize.usual
    let heights = [792.0 / 612, 1 / 1.414, 30].map { PageShape.height($0, at: size.thumb) }
    #expect(heights == [119, 65, 221])
    let layout = StayingLayout(heights: heights, title: 15)
    #expect(layout.tops[0] >= StayingLayout.edge + 15)
    for (index, next) in layout.tops.enumerated().dropFirst() {
      #expect(next - layout.tops[index - 1] - heights[index - 1] == StayingLayout.spacing)
    }
    #expect(layout.height == layout.tops[2] + 221 + StayingLayout.foot)
  }

  @MainActor
  @Test("The signs lie on the foot of a page, and all of them have room there", arguments: [2, 3])
  func signs(count: Int) {
    for size in [PagesSize.usual, .large] {
      for aspect in [792.0 / 612, 1 / 1.414, 0.1] {
        let page = CGSize(width: size.thumb, height: PageShape.height(aspect, at: size.thumb))
        let plate = PageSigns.frame(of: count, on: page, size: size)
        #expect(plate.minX >= 0 && plate.maxX <= page.width && plate.minY >= 0 && plate.maxY <= page.height)
        #expect(plate.midX == page.width / 2 && plate.width == CGFloat(count) * size.sign + 4)
      }
    }
  }

  @Test("The words count properly")
  func counting() {
    let words = Words.english.margin
    #expect(words.leftToFill(5) == "Five left to fill")
    #expect(words.leftToFill(1) == "One thing left")
    #expect(words.leftToFill(0) == "Ready to send")
    #expect(words.leftToFill(40) == "40 left to fill")
    #expect(words.held(2, 1) == "Two details blacked out, a page left out.")
    #expect(words.held(0, 1) == "A page is left out.")
    #expect(words.held(1, 0) == "One detail is blacked out.")
    #expect(words.held(0, 3) == "Three pages are left out.")
    #expect(words.held(0, 0) == nil && words.heldInShort(0, 0) == nil)
    #expect(words.heldInShort(1, 0) == "One detail blacked out" && words.heldInShort(0, 1) == "A page left out")
    #expect(words.heldAndFound(1, 0) == "1 place blacked out. Read it again.")
    #expect(words.heldAndFound(3, 2) == "3 places blacked out, 2 pages left out. Read it again.")
    #expect(words.below(3) == "3 more below")
    #expect(words.further("page 2") == "Further down, page 2")
  }

  @Test("What was blacked out is counted in words and called by its kind, and page numbers show how they count")
  func hidingWords() {
    let words = Words.english
    #expect(words.hiding.done(13, 1_200) == "13 details blacked out in 1,200 places.")
    #expect(words.hiding.done(1, 1) == "1 detail blacked out in 1 place.")
    #expect(words.hiding.hide(13) == "Black out 13 details" && words.hiding.hide(0) == "Black out")
    #expect(words.hiding.hide(1) == "Black out 1 detail" && words.hiding.hidePlaces(71) == "Black out 71 places")
    #expect(
      PrivateKind.allCases.map(words.hiding.kind)
        == [
          "Identity number", "Account number", "Date of birth", "Name", "Address", "Phone number", "Email address",
          "Company", "Date", "Amount",
        ])
    #expect(
      LabelChoices.Format.allCases.map { words.labels.formats($0, 24) } == [
        "1, 2, 3", "Page 1", "1 of 24", "Page 1 of 24", "1/24", "– 1 –", "i, ii, iii", "I, II, III", "a, b, c",
      ])
  }

  @Test("The menus are in title case, and everything in the window is in sentence case")
  func cases() {
    let words = Words.english
    let items = ["lens", "dark", "width", "contents", "notes", "goTo"]
    let inWindow =
      items.compactMap(words.card.titles) + ToolbarTool.allCases.map(words.tools.names) + [
        words.look.save, words.hiding.hide(2), words.splitting.splitAnyway, words.labels.numbers,
        words.index.addBookmark, words.index.removeBookmark, words.pages.blank, words.pages.fromFile,
        words.margin.editDetails, words.tools.moreFonts,
      ]
    #expect(inWindow.count == items.count + 14 + 10)
    for title in inWindow { #expect(title.dropFirst().allSatisfy { !$0.isUppercase }, "\(title)") }
    let menus = words.menus
    #expect(
      [menus.findPrivate, menus.pageNumbers, menus.addBookmark, menus.removeBookmark]
        == ["Find Private Details", "Page Numbers…", "Bookmark This Page", "Remove Bookmark"])
  }

  @Test("The confirmation says exactly what goes")
  func forgetting() {
    let some = ForgetRequest.everything(documents: 1, signatures: 2, details: 0)
    #expect(some.goes == ["Your work on 1 document", "Your 2 signatures"])
    let more = ForgetRequest.everything(documents: 0, signatures: 0, details: 0, hasSetAside: true, isClosed: true)
    #expect(more.goes == ["Your saved work, which can’t be opened right now", "What was set aside"])
    #expect(ForgetRequest.document(name: "Statement").question == "Forget Statement?")
    #expect(ForgetRequest.document(name: "Statement").goes.count == 3)
  }

  @Test("The letters of the tools are their own, and those without one say so")
  func letters() {
    let keys = ToolbarTool.allCases.compactMap { tool in tool.key.map { (tool, $0) } }
    #expect(String(keys.map(\.1)) == "vftshndewb")
    for (tool, key) in keys { #expect(ToolbarTool(key: Character(key.uppercased())) == tool) }
    #expect(ToolbarTool(key: "x") == nil)
  }

  @Test("The toolbar has all tools in the order of the work, with the saved things beside what needs them")
  func places() {
    #expect(ToolbarPlace.all.count == 18 && Set(ToolbarPlace.all).count == 18)
    #expect(ToolbarPlace.all.dropLast(3).filter { $0 != .yours } == ToolbarTool.allCases.map(ToolbarPlace.tool))
    #expect(ToolbarPlace.groups.last == [.pickPages, .numbers, .watermark])
    #expect(ToolbarPlace.groups[1].last == .yours)
    #expect(ToolbarPlace.tool(.date).next(1) == .yours && ToolbarPlace.yours.next(1) == .tool(.highlight))
    #expect(ToolbarPlace.tool(.select).next(-1) == .tool(.select), "it ends there")
    #expect(ToolbarPlace.tool(.fill).next(99) == .watermark)
  }

  @MainActor
  @Test("What there is no room for goes into a list, the last one first, and never one of the other fifteen")
  func listOfTools() {
    var known = 3
    for width in stride(from: CGFloat(1600), through: 900, by: -10) {
      for scale in [1, 1.45] {
        let measure = ToolbarMeasure(window: CGSize(width: width, height: 700), textScale: scale)
        let shown = measure.groups.flatMap { $0 }
        #expect(Array(shown.prefix(15)) == Array(ToolbarPlace.all.prefix(15)), "\(width)")
        #expect(shown.filter { $0 != .further } + measure.further == ToolbarPlace.all, "\(width)")
        #expect(shown.contains(.further) == !measure.further.isEmpty)
        if scale == 1 {
          #expect(3 - measure.further.count <= known, "\(width): less room, and more of them")
          known = 3 - measure.further.count
          #expect(measure.fontSize == 11.5, "\(width): the names stay as they are")
        }
      }
    }
    #expect(ToolbarMeasure(window: Measure.openingWindow).further.isEmpty)
    #expect(!ToolbarMeasure(window: Measure.smallestWindow).further.isEmpty)
    let shown = ToolbarMeasure(window: Measure.smallestWindow).groups.flatMap { $0 }
    #expect(ToolbarPlace.tool(.select).next(99, among: shown) == .further)
  }

  @MainActor
  @Test("The toolbar is as high as the window says, and the options are beside the tools where both fit")
  func toolbarMeasure() {
    let small = ToolbarMeasure(window: Measure.smallestWindow)
    let usual = ToolbarMeasure(window: Measure.openingWindow)
    let large = ToolbarMeasure(window: CGSize(width: 2505, height: 1303))
    #expect(small.hasOwnRow && usual.hasOwnRow && !large.hasOwnRow)
    #expect(small.optionHeight == 40 && usual.height == small.height && large.optionHeight == 0)
    // The names stay as large as they are, and only the space round them goes.
    #expect(small.fontSize == 11.5 && usual.fontSize == 11.5 && large.fontSize == 12.5)
    #expect(small.padding < usual.padding && usual.padding == 7)
    #expect(usual.icon == 21 && large.icon == 24)
    let bigger = ToolbarMeasure(window: Measure.openingWindow, textScale: 1.45)
    #expect(bigger.fontSize > 16 && bigger.height > usual.height)
  }

  @MainActor
  @Test("What waits has one line, and a long name gets a second one once it is filled in")
  func noteHeights() {
    let measure = NoteMeasure()
    func height(
      _ kind: MarginNote.Kind, _ title: String, _ detail: String? = nil, scale: CGFloat = 1, isActive: Bool = false
    )
      -> CGFloat
    {
      measure.height(
        of: MarginNote(id: "a", kind: kind, title: title, detail: detail, anchor: 0), isActive: isActive, scale: scale,
        width: Measure.margin)
    }
    #expect(height(.waiting, "City") == 26 && height(.waiting, "City", isActive: true) == 34)
    #expect(height(.suggestion("Port Ellery"), "City") == 35)
    #expect(height(.suggestion("Port Ellery"), "Town or city where you lived for five years") == 35)
    #expect(height(.suggestion("Port Ellery"), "Town or city where you lived for five years", isActive: true) == 51)
    #expect(height(.waiting, "City", scale: 1.45) > 34)
  }
}
