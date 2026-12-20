import CoreGraphics
import Foundation

/// Puts words that stand in rows and columns into a text that Numbers and Excel take for a table.
enum TableText {
  /// One line for each row, with a tab between the cells.
  static func text(of words: [PageWord]) -> String {
    rows(of: words).map { $0.joined(separator: "\t") }.joined(separator: "\n")
  }

  static func rows(of words: [PageWord]) -> [[String]] {
    guard !words.isEmpty else { return [] }
    let height = words.map(\.area.height).sorted()[words.count / 2]
    var rows: [[PageWord]] = []
    for word in words.sorted(by: { $0.area.midY > $1.area.midY }) {
      if let last = rows.last?.first, abs(last.area.midY - word.area.midY) < height * 0.5 {
        rows[rows.count - 1].append(word)
      } else {
        rows.append([word])
      }
    }
    // Words that are nearer to each other than a letter is wide belong to one cell.
    let cells = rows.map { row -> [(text: String, from: CGFloat, to: CGFloat)] in
      var cells: [(text: String, from: CGFloat, to: CGFloat)] = []
      for word in row.sorted(by: { $0.area.minX < $1.area.minX }) {
        if let last = cells.last, word.area.minX - last.to < height * 0.75 {
          cells[cells.count - 1] = (last.text + " " + word.text, last.from, max(last.to, word.area.maxX))
        } else {
          cells.append((word.text, word.area.minX, word.area.maxX))
        }
      }
      return cells
    }
    // A column is wherever cells of different rows stand over one another. Rows with the most cells say where.
    var columns: [(from: CGFloat, to: CGFloat)] = []
    for cell in cells.sorted(by: { $0.count > $1.count }).flatMap({ $0 }) {
      let touched = columns.indices.filter { columns[$0].from < cell.to && columns[$0].to > cell.from }
      switch touched.count {
      case 0: columns.append((cell.from, cell.to))
      case 1: columns[touched[0]] = (min(columns[touched[0]].from, cell.from), max(columns[touched[0]].to, cell.to))
      // A title over several columns parts nothing.
      default: break
      }
    }
    columns.sort { $0.from < $1.from }
    return cells.map { row in
      var line = [String](repeating: "", count: columns.count)
      for cell in row {
        let place =
          columns.indices.max { a, b in
            overlap(columns[a], cell) < overlap(columns[b], cell)
          } ?? 0
        line[place] += (line[place].isEmpty ? "" : " ") + cell.text
      }
      return line
    }
  }

  private static func overlap(
    _ column: (from: CGFloat, to: CGFloat), _ cell: (text: String, from: CGFloat, to: CGFloat)
  )
    -> CGFloat
  { min(column.to, cell.to) - max(column.from, cell.from) }
}
