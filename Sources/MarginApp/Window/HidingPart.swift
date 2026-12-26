import MarginUI
import SwiftUI

/// What was found to be private, one line for each detail. A place on the pages isn't listed, and nothing is asked again for
/// every step of scrolling, because nothing here says how far that has come.
struct HidingPart: View {
  let model: DocumentModel
  let hiding: Hiding

  var body: some View {
    let choice = hiding.choice
    PrivateList(
      stage, kinds: PrivateKind.allCases.compactMap { kind in choice.flatMap { Self.kind(kind, $0, hiding) } },
      chosen: choice?.chosen ?? PrivateList.Chosen(details: 0, places: 0, isWhole: true, staying: []),
      current: hiding.detailInHand, isGoing: hiding.isGoing,
      detail: { [hiding] in Self.detail($0, hiding) },
      actions: PrivateList.Actions(
        tickKind: { model.toggleHiding($0) }, tickOnly: { model.takeInHiding(only: $0) },
        open: { model.openHiding($0) }, tick: { model.toggleHiding(detail: $0) },
        show: { model.goToPrivatePlace(of: $0, backwards: $1) }, hide: { model.hideWhatWasFound() },
        cancel: { model.endHiding() }))
  }

  private var stage: PrivateList.Stage {
    guard let choice = hiding.choice else {
      let count = model.packet.pages.count
      return .reading(
        page: min(hiding.pagesRead + 1, count), count: count, part: hiding.progress ?? 0, soFar: hiding.soFar)
    }
    return choice.findings.isEmpty ? .nothing(unread: Words.current.hiding.unread(model.unreadPages)) : .found
  }

  private static func kind(_ kind: PrivateKind, _ choice: PrivateChoice, _ hiding: Hiding) -> PrivateList.Kind? {
    guard let details = choice.findings.kinds[kind] else { return nil }
    return PrivateList.Kind(
      kind, tick: choice.tick(of: kind), places: choice.findings.entries(of: kind).count,
      covered: choice.goingCount(of: kind), isOpen: kind.isUsuallyPrivate || hiding.open.contains(kind),
      details: details)
  }

  private static func detail(_ index: Int, _ hiding: Hiding) -> PrivateList.Detail {
    guard let choice = hiding.choice, choice.findings.details.indices.contains(index) else {
      return PrivateList.Detail("", kind: .name, tick: .none, places: 0, covered: 0)
    }
    return PrivateList.Detail(
      choice.findings.words(of: index), kind: choice.findings.details[index].kind, tick: choice.tick(of: index),
      places: choice.findings.entries(of: index).count, covered: choice.going[index],
      current: hiding.position(of: index), isCurrent: hiding.detailInHand == index)
  }
}
