import CoreGraphics
import Foundation
import MarginApp
import MarginCore

/// An application for a flat with a blank of every kind.
public struct ApplicationForm: FormReading {
  fileprivate static let rows: [(name: String, detail: DetailKind?)] = [
    ("Your name", .name), ("Occupation", nil), ("Phone", .phone), ("Address", .address), ("Do you smoke?", nil),
    ("Reason for moving", nil), ("Pets", nil),
  ]

  fileprivate static func line(_ row: Int) -> CGRect {
    CGRect(x: 72, y: 130 + CGFloat(row) * 58, width: 330, height: 20)
  }
  fileprivate static let toSign = CGRect(x: 72, y: 610, width: 260, height: 34)

  fileprivate static func box(_ index: Int, _ row: Int) -> CGRect {
    CGRect(x: 72 + CGFloat(index) * 70, y: line(row).minY + 5, width: 12, height: 12)
  }

  public init() {}

  public func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    func area(_ rect: CGRect) -> CGRect {
      CGRect(x: rect.minX, y: 792 - rect.maxY, width: rect.width, height: rect.height)
    }
    var blanks: [FormBlank] = []
    for (row, asked) in Self.rows.enumerated() {
      guard asked.name == "Do you smoke?" else {
        blanks.append(
          FormBlank(id: "row \(row)", kind: .line, area: area(Self.line(row)), name: asked.name, detail: asked.detail))
        continue
      }
      let choice = FormBlank.Choice(id: "smoke", name: asked.name)
      for (index, name) in ["Yes", "No"].enumerated() {
        blanks.append(FormBlank(id: name, kind: .tick, area: area(Self.box(index, row)), name: name, choice: choice))
      }
    }
    blanks.append(FormBlank(id: "sign", kind: .signature, area: area(Self.toSign), name: "Your signature"))
    return FormPage(blanks, isClearlyForm: true)
  }

  public func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

extension Papers {
  /// The paper of `ApplicationForm`.
  public static func application() -> Data {
    let toSign = ApplicationForm.toSign
    return pdf(1) { paper, _ in
      paper.write("Tenancy application", .display(26), at: (72, 84))
      for (row, asked) in ApplicationForm.rows.enumerated() {
        let area = ApplicationForm.line(row)
        paper.write(asked.name, .plain(9.5), at: (area.minX, area.minY - 4))
        if asked.name == "Do you smoke?" {
          for (index, name) in ["Yes", "No"].enumerated() {
            let box = ApplicationForm.box(index, row)
            paper.box(box, columns: 1)
            paper.write(name, .plain(9.5), at: (box.maxX + 6, box.maxY - 2))
          }
        } else {
          paper.line(area.minX, area.maxY, area.width)
        }
      }
      paper.line(toSign.minX, toSign.maxY, toSign.width)
      paper.write("Your signature", .plain(9.5), at: (toSign.minX, toSign.maxY + 12))
    }
  }
}
