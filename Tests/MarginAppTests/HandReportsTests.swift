import CoreGraphics
import Foundation
import Testing

@testable import MarginApp

/// Fingers on a trackpad and a screen that knows nothing of them: what is shown of each of its pictures.
@Suite("What a hand means between two reports")
struct HandReportsTests {
  /// Numbers that look like chance and are the same every time.
  private struct Chance {
    var state: UInt64 = 42
    mutating func next(upTo most: Double) -> Double {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(state >> 33) / Double(UInt64(1) << 31) * most
    }
  }

  private struct Report {
    let time: Double
    let heard: Double
    let size: CGFloat
  }

  /// A hand that makes the pages larger evenly, twice as large in half a second.
  private static func steady(every gap: Double, late: Double, seconds: Double = 2) -> [Report] {
    var chance = Chance()
    var heard = 0.0
    return stride(from: 0, to: seconds, by: gap).map { time in
      // One that is late never comes after the next one.
      heard = max(heard, time + chance.next(upTo: late))
      return Report(time: time, heard: heard, size: CGFloat(exp2(2 * time)))
    }
  }

  private struct Shown {
    var time: Double
    var size: CGFloat
    /// What had been said by then.
    var newest: CGFloat
  }

  /// What each picture of the screen shows.
  private static func shown(
    _ reports: [Report], beats: Double, until end: Double, _ hand: inout HandReports
  ) -> [Shown] {
    hand.begin(.init(size: reports[0].size, place: .zero), at: reports[0].time)
    var next = 1
    return stride(from: 0.0031, to: end, by: 1 / beats).compactMap { time in
      while next < reports.count, reports[next].heard <= time {
        let report = reports[next]
        hand.add(.init(size: report.size, place: .zero), at: report.time, heard: report.heard)
        next += 1
      }
      return hand.read(at: time).map { Shown(time: time, size: $0.size, newest: hand.newest?.size ?? 0) }
    }
  }

  /// How far each picture goes, for how far it would go if all went equally far.
  private static func steps(_ shown: [Shown]) -> [Double] {
    let steps = zip(shown, shown.dropFirst()).map { Double(log2($1.size / $0.size)) }
    let mean = steps.reduce(0, +) / Double(steps.count)
    return steps.map { $0 / mean }
  }

  @Test(
    "An even hand is shown evenly, however often the trackpad reports and however late that is heard",
    arguments: [8.0, 11, 17], [60.0, 120])
  func even(_ gap: Double, _ beats: Double) {
    for late in [0.0, 0.002, 0.004] {
      // One report every 17 ms that comes 4 ms late would need 21 ms, and the paper never hangs back that far.
      let most = gap / 1_000 + late > HandReports.most ? 0.05 : 0.03
      var hand = HandReports()
      let all = Self.shown(Self.steady(every: gap / 1_000, late: late), beats: beats, until: 1.9, &hand)
      // The first pictures lie before the hand has gone anywhere, and it learns how the trackpad reports.
      let steps = Self.steps(all.filter { $0.time > 0.5 })
      let uneven = sqrt(steps.map { ($0 - 1) * ($0 - 1) }.reduce(0, +) / Double(steps.count))
      #expect(uneven < most, "\(uneven) with \(gap) ms, \(late) s late")
      #expect(steps.max() ?? 9 < 1.25 && steps.min() ?? 0 > 0.75, "\(steps.min() ?? 0) to \(steps.max() ?? 0)")
      #expect(all.allSatisfy { $0.size <= $0.newest }, "nothing is guessed")
      // What it costs: the paper is this far behind the hand.
      let behind = all.filter { $0.time > 0.5 }.map { $0.time - Double(log2($0.size)) / 2 }
      #expect(behind.max() ?? 1 < 0.0205, "\(behind.max() ?? 1) s behind")
    }
  }

  @Test("Showing the newest report in each picture would be as uneven as it was")
  func newest() {
    // The measure itself, on what was done before.
    var hand = HandReports()
    let all = Self.shown(Self.steady(every: 0.008, late: 0.004), beats: 120, until: 1.9, &hand)
    let steps = Self.steps(all.filter { $0.time > 0.5 }.map { Shown(time: $0.time, size: $0.newest, newest: 0) })
    #expect(steps.max() ?? 0 > 1.8 && steps.min() ?? 1 < 0.1)
  }

  @Test("The delay is as long as the reports need, and changes so little at a time that nobody sees it")
  func delay() {
    for (gap, least, most) in [(0.008, 0.0105, 0.0125), (0.011, 0.0135, 0.0155), (0.017, 0.0175, 0.018)] {
      var hand = HandReports()
      var before = hand.delay
      let reports = Self.steady(every: gap, late: 0.004)
      hand.begin(.init(size: 1, place: .zero), at: 0)
      for report in reports.dropFirst() {
        hand.add(.init(size: report.size, place: .zero), at: report.time, heard: report.heard)
        #expect(abs(hand.delay - before) <= 0.000_251)
        before = hand.delay
      }
      #expect((least...most).contains(hand.delay), "\(hand.delay) for one every \(gap) s")
      // Fingers that rest say nothing about the trackpad, and an app that was busy doesn't either.
      let last = reports[reports.count - 1]
      hand.add(.init(size: 9, place: .zero), at: last.time + 0.2, heard: last.time + 0.2)
      hand.add(.init(size: 9, place: .zero), at: last.time + 0.208, heard: last.time + 0.3)
      #expect(hand.delay == before)
      // Another hand begins with what this one has learned.
      hand.begin(.init(size: 1, place: .zero), at: last.time + 1)
      #expect(hand.delay == before)
    }
  }

  @Test("Fingers that rest and go on do so without a jump", arguments: [40.0, 100, 250, 400], [60.0, 120])
  func rests(_ pause: Double, _ beats: Double) {
    // Half a second, a rest, and half a second more.
    let first = Self.steady(every: 0.008, late: 0.003, seconds: 0.5)
    let moved = first[first.count - 1]
    let start = moved.time + pause / 1_000
    let second = Self.steady(every: 0.008, late: 0.003, seconds: 0.5).dropFirst().map {
      Report(time: start + $0.time, heard: start + $0.heard, size: moved.size * $0.size)
    }
    var hand = HandReports()
    let all = Self.shown(first + second, beats: beats, until: start + 0.45, &hand)
    let usual = 2 / beats
    let steps = zip(all, all.dropFirst()).map { ($1.time, Double(log2($1.size / $0.size))) }
    #expect(steps.allSatisfy { $0.1 >= 0 && $0.1 < usual * 1.3 }, "\(steps.map(\.1).max() ?? 0) of \(usual)")
    let still = steps.filter { $0.0 > moved.time + 0.02 + 1 / beats && $0.0 < start }
    #expect(still.allSatisfy { $0.1 == 0 }, "nothing goes on by itself")
    #expect(all.allSatisfy { $0.size <= $0.newest })
  }

  @Test("Reports of nothing, two at the same time and one that is older than the last lose nothing of the way")
  func strangeTimes() {
    var hand = HandReports()
    hand.begin(.init(size: 1, place: .zero), at: 10)
    let said: [(time: Double, size: CGFloat)] = [
      (10.008, 1.01), (10.016, 1.01), (10.016, 1.02), (10.024, 1.03), (10.020, 1.04), (10.032, 1.05), (9, 1.06),
    ]
    var last: CGFloat = 1
    for (index, (time, size)) in said.enumerated() {
      let heard = 10.009 + Double(index) * 0.008
      hand.add(.init(size: size, place: .zero), at: time, heard: heard)
      let shown = hand.read(at: heard)?.size ?? 0
      #expect(shown >= last && shown <= size, "\(shown) after \(last)")
      last = shown
    }
    let end = hand.read(at: 10.2)?.size
    #expect(hand.newest?.size == 1.06 && end == 1.06)
    // A clock that runs ahead of ours isn't waited for.
    hand.add(.init(size: 1.1, place: .zero), at: 99, heard: 10.21)
    let ahead = hand.read(at: 10.23)?.size
    #expect(ahead == 1.1)
    // Nor does the paper go back if the screen says an earlier time than before.
    let earlier = hand.read(at: 10.1)?.size
    #expect(earlier == 1.1)
  }

  @Test("A hand that turns round is followed to where it was, and no further")
  func turningRound() {
    let there = (0..<30).map { 1 + CGFloat($0) * 0.01 }
    let sizes: [CGFloat] = there + there.reversed()
    let reports = sizes.enumerated().map { index, size in
      Report(time: Double(index) * 0.008, heard: Double(index) * 0.008 + 0.002, size: size)
    }
    var hand = HandReports()
    let all = Self.shown(reports, beats: 120, until: 0.6, &hand).map(\.size)
    let (most, last) = (all.max() ?? 0, all.last ?? 0)
    #expect(most <= there[29] && most > 1.275, "\(most)")
    #expect(abs(last - 1) < 0.0001, "\(last)")
    let turn = all.firstIndex(of: most) ?? 0
    #expect(Array(all[...turn]) == all[...turn].sorted())
    #expect(Array(all[turn...]) == all[turn...].sorted(by: >))
  }

  @Test("Between two reports the place of the hand is read like the size, straight on")
  func place() throws {
    var hand = HandReports()
    hand.begin(.init(size: 1, place: CGPoint(x: 100, y: 50)), at: 0)
    let first = hand.read(at: 0.005)
    #expect(first == .init(size: 1, place: CGPoint(x: 100, y: 50)))
    hand.add(.init(size: 4, place: CGPoint(x: 108, y: 46)), at: 0.008, heard: 0.008)
    let read = hand.read(at: hand.delay + 0.004)
    let middle = try #require(read)
    #expect(abs(middle.size - 2) < 0.0001, "half of the way from 1 to 4 is twice as large")
    #expect(abs(middle.place.x - 104) < 0.0001 && abs(middle.place.y - 48) < 0.0001)
    let end = hand.read(at: 1)
    #expect(end == .init(size: 4, place: CGPoint(x: 108, y: 46)))
  }
}
