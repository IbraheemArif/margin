import CoreGraphics

// Boxes that answer one question, so that a tick in one takes it away from the others.

extension [FormBlank] {
  /// Finds out which boxes belong together: those that the form itself calls one field, and a *Yes* with the *No* beside
  /// it. Others may be ticked as one likes, because nobody can tell from a page that only one of them is meant.
  ///
  /// - Parameter fields: The names of such fields, by the blanks they belong to.
  func withQuestions(_ fields: [FormBlank.ID: String], among words: [PageWord]) -> [FormBlank] {
    var blanks = self
    func join(_ together: [Int]) {
      guard together.count > 1 else { return }
      let choice = FormBlank.Choice(
        id: "one of " + blanks[together[0]].id, name: question(beside: together, among: words))
      for index in together { blanks[index].choice = choice }
    }
    let ticks = indices.filter { self[$0].kind == .tick }
    for (_, together) in Dictionary(grouping: ticks.filter { fields[self[$0].id] != nil }, by: { fields[self[$0].id] })
    {
      join(together)
    }
    for (first, second) in zip(ticks, ticks.dropFirst())
    where blanks[first].choice == nil && blanks[second].choice == nil {
      let (a, b) = (self[first], self[second])
      guard Answered(a.name) == .yes, Answered(b.name) == .no, abs(a.area.midY - b.area.midY) <= 5,
        (0...120).contains(b.area.minX - a.area.maxX)
      else { continue }
      join([first, second])
    }
    return blanks
  }

  /// What is printed on the same line before the first box, or else what the boxes say.
  private func question(beside boxes: [Int], among words: [PageWord]) -> String {
    let first = boxes.map { self[$0].area }.min { $0.minX < $1.minX } ?? .null
    // Another blank before it has words of its own.
    let start = filter { abs($0.area.midY - first.midY) <= 6 && $0.area.maxX < first.minX }.map(\.area.maxX).max() ?? 0
    let line = words.filter {
      abs($0.area.midY - first.midY) <= 6 && $0.area.minX >= start && $0.area.maxX <= first.minX + 2
    }.sorted { $0.area.minX < $1.area.minX }
    // Where a wide gap is, another column ends.
    let nearest = line.indices.last { $0 == 0 || line[$0].area.minX - line[$0 - 1].area.maxX > 28 }
    let text = nearest.map { line[$0...].map(\.text).joined(separator: " ") } ?? ""
    if text.contains(where: \.isLetter) { return text }
    // *Cat / Dog*. A long list is known by how it begins.
    var names = boxes.map { self[$0].name }
    let count = names.count
    while names.count > 2, names.joined(separator: " / ").count > 60 { names.removeLast() }
    return names.joined(separator: " / ") + (names.count < count ? " …" : "")
  }

  private enum Answered {
    case yes, no

    init?(_ label: String) {
      switch label.lowercased().filter(\.isLetter) {
      case "yes", "ja", "oui", "sí", "si", "sì", "sim": self = .yes
      case "no", "nein", "non", "nee", "não", "nej", "nei": self = .no
      default: return nil
      }
    }
  }
}
