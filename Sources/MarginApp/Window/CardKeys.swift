import AppKit
import MarginUI

// A card that hangs from the bar, worked with the keys alone. The keyboard itself stays where it was.

extension CardContent {
  enum Way { case up, down, left, right, next, previous }

  enum Goal: Equatable {
    case item(CardItem.ID)
    /// The card beside this one: 1 to the right, -1 to the left.
    case card(Int)
    /// There is nothing further that way.
    case stay
  }

  /// Where a key leads from the lit item, or from none. What can't be chosen now is passed over.
  func goal(from lit: CardItem.ID?, _ way: Way) -> Goal {
    let tiles = layouts.filter(\.isEnabled)
    let columns = groups.map { $0.items.filter(\.isEnabled) }
    let all = tiles + columns.joined()
    guard let first = all.first, let last = all.last else {
      return way == .left ? .card(-1) : way == .right ? .card(1) : .stay
    }
    guard let lit, let here = all.firstIndex(where: { $0.id == lit }) else {
      return switch way {
      case .down, .next: .item(first.id)
      case .up, .previous: .item(last.id)
      case .left: .card(-1)
      case .right: .card(1)
      }
    }
    switch way {
    case .next: return .item(all[(here + 1) % all.count].id)
    case .previous: return .item(all[(here + all.count - 1) % all.count].id)
    default: break
    }
    if let tile = tiles.firstIndex(where: { $0.id == lit }) { return goal(fromTile: tile, in: tiles, columns, way) }
    guard let column = columns.firstIndex(where: { $0.contains { $0.id == lit } }),
      let row = columns[column].firstIndex(where: { $0.id == lit })
    else { return .stay }
    switch way {
    case .up:
      if row > 0 { return .item(columns[column][row - 1].id) }
      // The small drawings lie over all columns, so this is the one over the beginning of this column.
      let over = layouts[(column * layouts.count / max(groups.count, 1))...].first(where: \.isEnabled) ?? tiles.last
      return over.map { .item($0.id) } ?? .stay
    case .down: return row + 1 < columns[column].count ? .item(columns[column][row + 1].id) : .stay
    default:
      let step = way == .left ? -1 : 1
      var next = column + step
      while columns.indices.contains(next), columns[next].isEmpty { next += step }
      guard columns.indices.contains(next) else { return .card(step) }
      // At the same height, or as near to it as can be.
      let height = groups[column].items.firstIndex { $0.id == lit } ?? 0
      let items = groups[next].items.enumerated().filter(\.element.isEnabled)
      return items.min { abs($0.offset - height) < abs($1.offset - height) }.map { .item($0.element.id) } ?? .stay
    }
  }

  private func goal(fromTile tile: Int, in tiles: [CardItem], _ columns: [[CardItem]], _ way: Way) -> Goal {
    switch way {
    case .left: return tile > 0 ? .item(tiles[tile - 1].id) : .card(-1)
    case .right: return tile + 1 < tiles.count ? .item(tiles[tile + 1].id) : .card(1)
    case .down:
      let place = layouts.firstIndex { $0.id == tiles[tile].id } ?? 0
      let under =
        columns.indices.contains(place * groups.count / layouts.count) ? place * groups.count / layouts.count : 0
      return (columns[under].first ?? columns.joined().first).map { .item($0.id) } ?? .stay
    default: return .stay
    }
  }
}

extension DocumentWindowController {
  /// One of the words in the bar was pressed, or the pointer has come to it while another card was open.
  func open(_ card: BarCard, at middle: CGFloat) {
    guard state.card?.card != card else { return state.card = nil }
    state.card = OpenCard(card: card, middle: middle)
    // With the pointer one sees where one is. With the keys something has to say it.
    if documentWindow?.isKeyed == true || NSWorkspace.shared.isVoiceOverEnabled { light(.down) }
  }

  /// While a card is open every key is for it. One that means nothing there closes it, and does nothing else.
  func takeCardKey(_ event: NSEvent) {
    guard let open = state.card else { return }
    let flags = event.modifierFlags.intersection([.command, .control, .option])
    let isSpace = event.charactersIgnoringModifiers == " "
    guard flags.isEmpty, event.specialKey != nil || isSpace else { return state.card = nil }
    switch event.specialKey {
    case .upArrow: light(.up)
    case .downArrow: light(.down)
    case .leftArrow: light(.left)
    case .rightArrow: light(.right)
    case .tab: light(event.modifierFlags.contains(.shift) ? .previous : .next)
    case .backTab: light(.previous)
    case .carriageReturn, .enter, .newline, nil:
      // Held down it would turn a page round and round, and the press that opened the card isn't one on it.
      guard !event.isARepeat else { return }
      guard let item = items(of: open.card).first(where: { $0.id == state.lit && $0.isEnabled }) else {
        return state.card = nil
      }
      take(item)
    default: state.card = nil
    }
  }

  /// Does what an item says, for a click on it as for a key.
  func take(_ item: CardItem) {
    if !item.isRepeated { state.card = nil }
    choose(item)
  }

  /// The pointer is over an item, or has left it. One that only rests while the keys move the light says nothing.
  func pointerLights(_ id: CardItem.ID?) {
    if let place = state.keyedAt, place == documentWindow?.pointer { return }
    state.keyedAt = nil
    if state.lit != id { state.lit = id }
  }

  private func light(_ way: CardContent.Way) {
    guard let open = state.card else { return }
    let goal = content(of: open.card).goal(from: state.lit, way)
    switch goal {
    case .stay: return
    case .item(let id): state.lit = id
    case .card(let step):
      let all = BarCard.allCases
      let next = all[((all.firstIndex(of: open.card) ?? 0) + step + all.count) % all.count]
      state.card = OpenCard(card: next, middle: state.words[next] ?? open.middle)
      let content = content(of: next)
      let column = step < 0 ? content.groups.last(where: { $0.items.contains(where: \.isEnabled) })?.items : nil
      state.lit = (column ?? content.all).first(where: \.isEnabled)?.id
    }
    state.keyedAt = documentWindow?.pointer
    // Nothing that has the keyboard has changed, so VoiceOver wouldn't say it by itself.
    if let item = items(of: state.card?.card ?? open.card).first(where: { $0.id == state.lit }) {
      desk?.accessibility.say(
        [item.title, item.isOn ? Words.current.cards.isOn : nil, item.detail].compactMap { $0 }.joined(separator: ", "))
    }
  }

  private func items(of card: BarCard) -> [CardItem] { content(of: card).all }

  private var documentWindow: DocumentWindow? { window as? DocumentWindow }
}

extension CardContent {
  /// Everything on it, as it is read.
  var all: [CardItem] { layouts + groups.flatMap(\.items) }
}
