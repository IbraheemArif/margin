import CoreGraphics
import Foundation
import MarginApp
import MarginCore

/// Knows the blanks of the made-up sample documents, and makes one wherever someone clicks.
///
/// The tests of the window know exactly what is on these, whatever the rules that find blanks become.
public struct SampleForms: FormReading {
  public init() {}

  private func form(on page: Page) -> Form? {
    // None of the samples is longer than that.
    guard let (file, index) = page.source, file.pageCount <= 3 else { return nil }
    let text = file.withPage(index) { $0.string ?? "" } ?? ""
    return Self.forms.first { $0.says.allSatisfy(text.contains) }
  }

  public func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    guard let form = form(on: page) else { return FormPage([]) }
    let blanks = form.blanks.map { blank in
      var blank = blank
      blank.area = blank.area.applying(page.fromFile)
      blank.cells = blank.cells.map { $0.applying(page.fromFile) }
      return blank
    }
    return FormPage(blanks, isClearlyForm: true)
  }

  public func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? {
    // All the blanks of the samples are known, and the rest of them is bare paper.
    guard form(on: page) == nil else { return nil }
    return try await OwnBlank.at(point, on: page)
  }
}

extension SampleForms {
  private struct Form {
    /// Words that are on this page and on no other.
    let says: [String]
    let blanks: [FormBlank]
  }

  /// `top` is measured down from the top of a letter-size page, the way the samples are laid out.
  private static func area(_ x: CGFloat, top: CGFloat, _ width: CGFloat, _ height: CGFloat)
    -> CGRect
  {
    CGRect(x: x, y: 792 - top - height, width: width, height: height)
  }

  private static func comb(_ count: Int, in area: CGRect) -> [CGRect] {
    let width = area.width / CGFloat(count)
    return (0..<count).map {
      CGRect(x: area.minX + width * CGFloat($0), y: area.minY, width: width, height: area.height)
    }
  }

  private static let forms: [Form] = {
    let postcode = area(392, top: 199, 102.75, 20)
    let born = area(292, top: 257, 136.75, 20)
    let animal = FormBlank.Choice(id: "animal", name: "Cat or dog")
    return [
      Form(
        says: ["New patient", "Foundry Lane Animal Clinic"],
        blanks: [
          FormBlank(
            id: "name", kind: .line, area: area(40, top: 104, 322, 22), name: "Your name",
            detail: .name),
          FormBlank(
            id: "phone", kind: .line, area: area(392, top: 104, 180, 22), name: "Phone",
            detail: .phone),
          FormBlank(
            id: "address", kind: .line, area: area(40, top: 150, 532, 22), name: "Address",
            detail: .address),
          FormBlank(
            id: "city", kind: .line, area: area(40, top: 196, 322, 22), name: "City",
            detail: .city),
          FormBlank(
            id: "postcode", kind: .comb, area: postcode, cells: comb(6, in: postcode),
            name: "Postcode", detail: .postcode),
          FormBlank(
            id: "animal", kind: .line, area: area(40, top: 254, 212, 22), name: "Animal’s name"),
          FormBlank(
            id: "born", kind: .comb, area: born, cells: comb(8, in: born), name: "Date of birth"),
          FormBlank(
            id: "cat", kind: .tick, area: area(462, top: 261, 12, 12), name: "Cat", choice: animal),
          FormBlank(
            id: "dog", kind: .tick, area: area(512, top: 261, 12, 12), name: "Dog", choice: animal),
          FormBlank(
            id: "more", kind: .block, area: area(40, top: 300, 532, 48),
            name: "Anything we should know?", isOptional: true),
        ]),
      Form(
        says: ["What we agreed", "Agreement 2046"],
        blanks: [
          FormBlank(
            id: "tenant", kind: .signature, area: area(320, top: 594, 237, 38),
            name: "Your signature")
        ]),
    ]
  }()
}
