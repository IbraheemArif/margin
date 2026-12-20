import AppKit
import SwiftUI

/// One thing the app may offer when a blank asks for it.
public struct DetailField: Identifiable, Equatable, Sendable {
  public enum Width: Sendable {
    case full, half
  }

  public var id: String
  public var label: String
  public var value: String
  public var width: Width

  public init(id: String, label: String, value: String = "", width: Width = .half) {
    self.id = id
    self.label = label
    self.value = value
    self.width = width
  }

  /// More letters than this can't be kept, and nobody has an address that long.
  public static let mostLetters = 10_000

  /// The fields forms ask for most, in the order people write them.
  public static func standard(_ values: [String: String] = [:]) -> [DetailField] {
    let words = Words.current.details
    let fields: [(String, String, Width)] = [
      ("name", words.name, .full), ("phone", words.phone, .half), ("email", words.email, .half),
      ("address", words.address, .full), ("city", words.city, .half), ("postcode", words.postcode, .half),
      ("birthDate", words.birthDate, .half),
    ]
    return fields.map { DetailField(id: $0.0, label: $0.1, value: values[$0.0] ?? "", width: $0.2) }
  }

  /// The same with the parts of a name that were saved by themselves, under the whole one. Nobody else is asked for
  /// them, because they are taken from the name.
  public static func standard(withGivenNames given: Int, familyNames family: Int) -> [DetailField] {
    let words = Words.current.details
    // One of each share a line.
    let width = given == 1 && family == 1 ? Width.half : .full
    var fields = standard()
    let parts = [("givenName", words.givenName, given), ("familyName", words.familyName, family)]
    fields.insert(
      contentsOf: parts.filter { $0.2 > 0 }.map { DetailField(id: $0.0, label: $0.1, width: width) }, at: 1)
    return fields
  }
}

/// Name, address and so on. It looks like a form, because that is where the words will go.
public struct DetailsEditor: View {
  @Binding private var fields: [DetailField]
  @Themed private var theme
  @FocusState private var focus: DetailField.ID?
  /// Shows a field as if it were being typed in, for the gallery.
  private let shown: DetailField.ID?

  public init(fields: Binding<[DetailField]>) {
    self.init(fields: fields, shown: nil)
  }

  package init(fields: Binding<[DetailField]>, shown: DetailField.ID?) {
    _fields = fields
    self.shown = shown
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      ForEach(rows, id: \.first) { row in
        HStack(alignment: .top, spacing: 24) {
          ForEach(row, id: \.self) { id in
            if let index = fields.firstIndex(where: { $0.id == id }) {
              BlankField(
                label: fields[index].label, text: $fields[index].value, hasFocus: (focus ?? shown) == id
              )
              .focused($focus, equals: id)
            }
          }
          if row.count == 1, fields.first(where: { $0.id == row[0] })?.width == .half {
            Color.clear.frame(height: 1)
          }
        }
      }
    }
  }

  /// Fields that are half as wide share a line.
  private var rows: [[DetailField.ID]] {
    var rows: [[DetailField.ID]] = []
    var isOpen = false
    for field in fields {
      if field.width == .half, isOpen {
        rows[rows.count - 1].append(field.id)
        isOpen = false
      } else {
        rows.append([field.id])
        isOpen = field.width == .half
      }
    }
    return rows
  }
}

/// A line to write on with its name printed under it, lit the way a blank on the page is.
private struct BlankField: View {
  let label: String
  @Binding var text: String
  let hasFocus: Bool
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      TextField("", text: $text)
        .textFieldStyle(.plain)
        .onChange(of: text) { before, now in
          // Said here and not when it is kept. Something long on the clipboard is the likeliest reason.
          guard now.count > DetailField.mostLetters, before.count <= DetailField.mostLetters else { return }
          text = before
          NSSound.beep()
        }
        .font(.system(size: 14.5 * theme.textScale, weight: .medium))
        .foregroundStyle(Palette.pen.color)
        .tint(Palette.find.color)
        .accessibilityLabel(label)
        .padding(.horizontal, 4)
        .frame(height: theme.line(28))
        .background {
          LinearGradient(
            colors: [Palette.find.opacity(0.07).color, Palette.find.opacity(0.17).color], startPoint: .top,
            endPoint: .bottom
          )
          .opacity(hasFocus ? 1 : 0)
        }
        .overlay(alignment: .bottom) {
          (hasFocus ? Palette.find : theme.signatureLine).color
            .frame(height: hasFocus ? 2 : 1)
            .offset(y: hasFocus ? 1 : 0)
        }
      Text(label)
        .font(theme.font(.second))
        .foregroundStyle(theme.paperSoft.color)
        .padding(.leading, 4)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .animation(theme.animation(.hover), value: hasFocus)
  }
}
