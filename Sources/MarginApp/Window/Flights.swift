import MarginCore
import MarginUI
import Observation
import SwiftUI

/// Pages on their way to the margin, or back.
@MainActor
@Observable
public final class Flights {
  struct Flight: Identifiable {
    let id: Page.ID
    let image: Image?
    /// On the desk.
    var page: CGRect
    /// In the margin: across from its left edge, and down from the top of the first page.
    var note: CGRect
    var goesToMargin: Bool
  }

  private(set) var all: [Flight] = []
  /// Called when a page has arrived.
  @ObservationIgnored var landed: (Page.ID) -> Void = { _ in }

  func isFlying(_ id: Page.ID) -> Bool { all.contains { $0.id == id } }

  func isFlying(toMargin id: Page.ID) -> Bool { all.contains { $0.id == id && $0.goesToMargin } }

  /// Sends a page off, or turns it round if it is on its way already.
  func start(_ flight: Flight) {
    guard let index = all.firstIndex(where: { $0.id == flight.id }) else {
      return all.append(flight)
    }
    all[index].goesToMargin = flight.goesToMargin
    if flight.goesToMargin { all[index].note = flight.note } else { all[index].page = flight.page }
  }

  func land(_ id: Page.ID) {
    guard isFlying(id) else { return }
    all.removeAll { $0.id == id }
    landed(id)
  }
}

/// Draws the pages that are in the air, over the paper and the margin.
struct FlightsView: View {
  let flights: Flights
  let place: DeskPlace
  let paperTop: () -> CGFloat

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      ForEach(flights.all) { flight in
        FlyingPage(flight: flight, path: path(flight)) { flights.land(flight.id) }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Both ends move with the desk while it scrolls.
  private func path(_ flight: Flights.Flight) -> FlightPath {
    FlightPath(
      start: flight.page.offsetBy(dx: -place.left, dy: -(place.scroll + paperTop())),
      end: flight.note.offsetBy(dx: place.marginLeft, dy: -place.scroll))
  }
}

private struct FlyingPage: View {
  let flight: Flights.Flight
  let path: FlightPath
  let onLanding: () -> Void

  @Themed private var theme
  /// 0 on the paper and 1 in the margin.
  @State private var progress: Double?
  @State private var turns = 0

  var body: some View {
    PageFlight(
      image: flight.image, path: path, progress: progress ?? (flight.goesToMargin ? 0 : 1)
    )
    .onAppear { go() }
    .onChange(of: flight.goesToMargin) { go() }
  }

  private func go() {
    turns += 1
    let turn = turns
    if progress == nil { progress = flight.goesToMargin ? 0 : 1 }
    withAnimation(theme.animation(.page), completionCriteria: .logicallyComplete) {
      progress = flight.goesToMargin ? 1 : 0
    } completion: {
      // Turned round before it arrived: that flight ends somewhere else.
      if turn == turns { onLanding() }
    }
  }
}
