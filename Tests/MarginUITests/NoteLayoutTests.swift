import CoreGraphics
import Testing

@testable import MarginUI

@Suite("Notes in the margin")
struct NoteLayoutTests {
  typealias Item = NoteLayout.Item<String>

  func items(_ anchors: [CGFloat], height: CGFloat = 34) -> [Item] {
    anchors.enumerated().map { Item(id: "\($0.offset)", anchor: $0.element, height: height) }
  }

  func gaps(_ places: [NoteLayout.Place<String>]) -> [CGFloat] {
    zip(places, places.dropFirst()).map { $1.top - $0.bottom }
  }

  @Test("A note with room sits level with its place on the page")
  func level() {
    let places = NoteLayout.places(for: items([100, 200, 300]), active: nil)
    #expect(places.map(\.middle) == [100, 200, 300])
  }

  @Test("Two notes that want the same place: the later one moves down, eight apart")
  func pushedDown() {
    let places = NoteLayout.places(for: items([100, 100, 110]), active: nil)
    #expect(places[0].middle == 100)
    #expect(gaps(places) == [8, 8])
  }

  @Test("An arrow leads to a blank only from a note that lies level with it")
  func arrows() {
    let places = NoteLayout.places(for: items([100, 110]), active: nil, top: 90)
    #expect(places[0].isLevel(with: 100) && !places[1].isLevel(with: 110), "\(places)")
    // How near that is follows from how high the blank is.
    #expect(places[0].isLevel(with: 130, within: 30) && !places[0].isLevel(with: 130, within: 17), "\(places)")
  }

  @Test("The active note keeps its place, and those before it move up")
  func activeStays() {
    let places = NoteLayout.places(for: items([200, 200, 200, 200]), active: "2")
    #expect(places.map(\.id) == ["0", "1", "2", "3"])
    #expect(places[2].middle == 200)
    #expect(gaps(places) == [8, 8, 8])
  }

  @Test("The active note moves only as far as it must when nothing fits above it")
  func activeNearTop() {
    let places = NoteLayout.places(for: items([20, 20, 20]), active: "2")
    #expect(places[0].top == 0)
    #expect(gaps(places) == [8, 8])
  }

  @Test("Beside a page that is shown alone, no note begins under the head", arguments: [nil, "1", "2"])
  func pageShownAlone(active: String?) {
    let page = [
      Item(id: "0", anchor: 30, height: 34), Item(id: "1", anchor: 830, height: 34, start: 800),
      Item(id: "2", anchor: 840, height: 34, start: 800), Item(id: "3", anchor: 1_100, height: 34, start: 800),
    ]
    let places = NoteLayout.places(for: page, active: active, top: 100)
    #expect(places.map(\.top) == [100, 900, 942, 1_083])
  }

  @Test("A note far from the crowd is not moved by it")
  func unaffected() {
    let places = NoteLayout.places(for: items([200, 200, 600]), active: "1")
    #expect(places[2].middle == 600)
  }

  @Test("Notes are put in the order of the page, and equal ones keep their order")
  func order() {
    let places = NoteLayout.places(for: items([300, 100, 300, 100]), active: nil)
    #expect(places.map(\.id) == ["1", "3", "0", "2"])
  }

  @Test("Forty notes never touch, whichever one is active", arguments: [nil, "0", "7", "20", "39"])
  func many(active: String?) {
    let crowd = (0..<40).map { Item(id: "\($0)", anchor: 60 + CGFloat($0 / 4) * 47, height: $0 % 3 == 0 ? 55 : 34) }
    let places = NoteLayout.places(for: crowd, active: active)
    #expect(places.count == 40)
    #expect(gaps(places).allSatisfy { $0 >= 8 })
    #expect(places.allSatisfy { $0.top >= 0 && $0.top == $0.top.rounded() })
    // The order is the order of the page, whatever else moves.
    #expect(places.map(\.id) == crowd.map(\.id))
  }

  @Test("Choosing another note never changes the order")
  func stableOrder() {
    let crowd = items([100, 105, 110, 115, 120])
    let orders = crowd.map { NoteLayout.places(for: crowd, active: $0.id).map(\.id) }
    #expect(Set(orders).count == 1)
  }

  @Test("No notes, one note and an active note that is gone")
  func edges() {
    #expect(NoteLayout.places(for: [Item](), active: nil).isEmpty)
    #expect(NoteLayout.places(for: items([50]), active: "0").map(\.middle) == [50])
    let gone = NoteLayout.places(for: items([50, 60]), active: "9")
    #expect(gone == NoteLayout.places(for: items([50, 60]), active: nil))
  }

  @Test("What is out of view is counted on its own side, nearest first")
  func hidden() {
    let places = NoteLayout.places(for: items([50, 150, 250, 350, 450]), active: nil)
    let hidden = NoteLayout.hidden(places, visible: 200...300)
    #expect(hidden.above.map(\.id) == ["1", "0"])
    #expect(hidden.below.map(\.id) == ["3", "4"])
    let all = NoteLayout.hidden(places, visible: 0...1000)
    #expect(all.above.isEmpty && all.below.isEmpty)
  }

  @Test("A note goes under the head as a whole and is counted then, and only a high one goes line by line")
  func goesUnderAsAWhole() {
    let row = NoteLayout.Place(id: "row", top: 100, height: 26)
    let high = NoteLayout.Place(id: "high", top: 140, height: 300)
    func share(_ place: NoteLayout.Place<String>, _ edge: CGFloat) -> CGFloat {
      NoteLayout.share(of: place, under: edge)
    }
    #expect(share(row, 0) == 1 && share(row, 100) == 1)
    #expect(share(row, 106) == 0.5 && share(row, 112) == 0 && share(row, 126) == 0, "before a letter of it is cut")
    #expect(share(high, 380) == 1, "its last lines can be read")
    #expect(share(high, 392) == 0)
    // What is seen isn't counted, and what is counted isn't seen, wherever the margin is scrolled to.
    for edge in stride(from: CGFloat(0), to: 460, by: 1) {
      let hidden = NoteLayout.hidden([row, high], visible: edge...1000).above
      #expect(Set(hidden.map(\.id)) == Set([row, high].filter { share($0, edge) < 0.5 }.map(\.id)))
    }
  }

  @Test(
    "A note that stays with its page is under the head for as long as the upper half of that is in view, and never jumps",
    arguments: [198.0, 446, 893, 6_336], [90.0, 170, 330])
  func staysWithItsPage(page: CGFloat, head: CGFloat) {
    let pages = (0..<40).map { number in
      let top = CGFloat(number) * (page + 14)
      return top...(top + page)
    }
    // Two of three are crooked, so that some have the next one right behind them.
    let crooked = pages.indices.filter { $0 % 3 != 1 }
    let own = NoteLayout.places(
      for: crooked.map { Item(id: "\($0)", anchor: pages[$0].lowerBound + min(page * 0.063, 60), height: 30) },
      active: nil, top: head)
    let staying = NoteLayout.staying(own.map { ($0, pages[Int($0.id)!]) }, under: head)
    var before: [String: CGFloat] = [:]
    for step in 0..<3_000 {
      let scroll = CGFloat(step)
      let held = NoteLayout.held(staying, under: scroll + head, to: scroll + 700)
      #expect(gaps(held.places).allSatisfy { $0 >= Measure.noteSpacing }, "at \(scroll)")
      var now: [String: CGFloat] = [:]
      for place in held.places {
        now[place.id] = place.top - scroll
        // The paper goes by one point, so nothing goes by more than that, and never down again.
        if let last = before[place.id] { #expect((-1...0).contains(now[place.id]! - last), "\(place.id) at \(scroll)") }
      }
      before = now
      for number in crooked where pages[number].lowerBound < scroll && scroll < (pages[number].lowerBound + page / 2) {
        #expect((now["\(number)"] ?? 0) >= head, "\(number) at \(scroll)")
      }
      // Whatever isn't among them is further up or further down, and is counted there.
      let first = held.places.first.flatMap { place in staying.firstIndex { $0.place.id == place.id } }
      #expect(first == nil || first == held.gone)
      #expect(
        held.places.allSatisfy { place in place == own.first { $0.id == place.id } || held.foot! >= place.bottom })
    }
  }

  @Test("While the paper moves one note is made for each picture before it is seen, and those left behind go together")
  @MainActor
  func oneAtATime() {
    let measure = NoteMeasure()
    var placed = NoteMeasure.Placed()
    placed.ids = (0..<300).map(String.init)
    placed.places = (0..<300).map { NoteLayout.Place(id: $0, top: CGFloat($0) * 40, height: 30) }
    // At rest all of them are there.
    #expect(measure.made(10..<40, seen: 18..<32, of: placed) == 10..<40)
    // The paper goes on by three notes, and one is made for each picture.
    #expect(measure.made(13..<43, seen: 21..<35, of: placed) == 10..<41)
    #expect(measure.made(13..<43, seen: 21..<35, of: placed) == 10..<42)
    #expect(measure.made(13..<43, seen: 21..<35, of: placed) == 10..<43)
    #expect(measure.made(13..<43, seen: 21..<35, of: placed) == 10..<43)
    // What is seen is there at once.
    #expect(measure.made(24..<54, seen: 32..<46, of: placed) == 10..<47)
    #expect(measure.made(36..<66, seen: 44..<58, of: placed) == 10..<59)
    // Too many are out of sight by then, and go in one picture.
    #expect(measure.made(44..<74, seen: 52..<66, of: placed) == 44..<67)
    // Smaller pages have more notes beside them, over and under the hand.
    #expect(measure.made(36..<82, seen: 48..<70, of: placed) == 44..<71)
    #expect(measure.made(36..<76, seen: 48..<70, of: placed) == 43..<71)
    // After a leap they are all made.
    #expect(measure.made(200..<230, seen: 208..<222, of: placed) == 200..<230)
    // And so are other notes.
    placed.ids.removeLast()
    placed.places.removeLast()
    #expect(measure.made(201..<231, seen: 209..<223, of: placed) == 201..<231)
  }

  @Test("Rounded to half points a note is never more than a quarter of one from where it belongs")
  func halfPoints() {
    for step in 0..<40 {
      let anchor = 100 + CGFloat(step) * 0.13
      let place = NoteLayout.places(for: items([anchor]), active: nil, step: 0.5)[0]
      #expect(abs(place.middle - anchor) <= 0.25 + 1e-9 && (place.top * 2).rounded() == place.top * 2)
    }
  }
}
