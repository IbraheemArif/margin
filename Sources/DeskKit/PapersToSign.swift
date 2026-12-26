import CoreGraphics
import Foundation

// Made-up papers that several people sign, the way they are printed in life. Nobody in them exists.
extension Papers {
  /// A lease: the tenant signs on pages 2, 4 and 5, the landlord and a witness on page 5.
  ///
  /// - Parameters:
  ///   - tenant: A name that is printed under the tenant's last line.
  ///   - hasBareLine: Under the last of them is one more line, and nothing says whose it is.
  public static func lease(tenant: String? = nil, hasBareLine: Bool = false) -> Data {
    pdf(5) { paper, number in
      paper.write(
        ["Lease", "The rent", "The house", "The deposit", "Signatures"][number - 1], .display(26), at: (54, 80))
      if number < 5 {
        paper.paragraph(
          "The rent is paid on the first day of each month. The house is kept clean and dry, and whatever breaks is "
            + "mended within two weeks. Nobody keeps anything on the stairs, and the garden is for everybody.",
          .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 90), leading: 18)
      }
      switch number {
      case 2: toSign(paper, 300, "Tenant’s signature")
      case 4: toSign(paper, 300, "Signature of tenant")
      case 5:
        for (row, name) in ["TENANT", "LANDLORD", "WITNESS"].enumerated() {
          let y = 180 + CGFloat(row) * 130
          paper.write(name, .bold(11), at: (54, y - 50))
          toSign(paper, y, "Signature")
          if row == 0, let tenant { paper.write(tenant, .plain(9.5), at: (54, y + 26)) }
        }
        if hasBareLine {
          paper.write("X", .plain(11), at: (42, 560))
          paper.line(54, 560, 260)
        }
      default: break
      }
    }
  }

  /// A form of a hospital that the patient signs, or whoever is there for a child.
  public static func consent() -> Data {
    pdf(1) { paper, _ in
      paper.write("Consent to treatment", .display(26), at: (54, 80))
      paper.paragraph(
        "I have been told what will be done, and I agree to it. I could ask whatever I wanted to know.", .serif(12),
        in: CGRect(x: 54, y: 110, width: 500, height: 60), leading: 18)
      for (y, name) in [(220.0, "Patient’s name"), (260, "Date of birth"), (300, "Phone")] {
        paper.line(54, y, 300)
        paper.write(name, .plain(9.5), at: (54, y + 12))
      }
      toSign(paper, 380, "Signature of patient")
      toSign(paper, 460, "Parent/guardian signature (if the patient is under 16)")
    }
  }

  /// A contract of work, with the two sides beside each other and their names under the lines.
  public static func employment() -> Data {
    pdf(1) { paper, _ in
      paper.write("Employment agreement", .display(26), at: (54, 80))
      paper.paragraph(
        "The employee begins on the first of March and works four days a week. The employer pays on the last day of each "
          + "month. Both sides agree to this and sign below.",
        .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 60), leading: 18)
      for (x, side, name, what) in [
        (54.0, "For the employer", "Olive Penn", "Head of People"), (330, "The employee", "Nora Ellis", ""),
      ] {
        paper.write(side, .bold(11), at: (x, 260))
        paper.line(x, 320, 220)
        paper.write(name, .plain(9.5), at: (x, 333))
        if !what.isEmpty { paper.write(what, .plain(9.5), at: (x, 346)) }
        paper.line(x, 390, 120)
        paper.write("Date", .plain(9.5), at: (x, 402))
      }
    }
  }

  /// Two people rent together, and both sign on each of two pages, one beside the other.
  ///
  /// - Parameter names: What stands under the two lines.
  public static func shared(_ names: [String] = ["Tenant 1", "Tenant 2"]) -> Data {
    pdf(2) { paper, number in
      paper.write(number == 1 ? "House rules" : "Signatures", .display(26), at: (54, 80))
      for (x, name) in zip([54.0, 330], names) {
        paper.line(x, 300, 220)
        paper.write("\(name) signature", .plain(9.5), at: (x, 313))
      }
      if number == 2 { toSign(paper, 400, "Landlord signature") }
    }
  }

  /// Two people rent together, and both sign on each of two pages, with their names under the lines.
  public static func flatmates(_ names: [String] = ["Nora Ellis", "Lena Novak"]) -> Data {
    pdf(2) { paper, number in
      paper.write(number == 1 ? "House rules" : "Lease", .display(26), at: (54, 80))
      paper.paragraph(
        "The rent is paid on the first day of each month. The house is kept clean and dry, and whatever breaks is "
          + "mended within two weeks. Nobody keeps anything on the stairs, and the garden is for everybody.",
        .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 90), leading: 18)
      for (x, name) in zip([54.0, 330], names) {
        paper.line(x, 300, 220)
        paper.write("Signature", .plain(9.5), at: (x, 313))
        paper.write(name, .plain(9.5), at: (x, 327))
      }
    }
  }

  /// The end of a lease with one line under the other for each tenant, and nothing but that word under them.
  ///
  /// - Parameter says: What stands over all of them.
  public static func tenantsUnderEachOther(says: String? = nil) -> Data {
    pdf(1) { paper, _ in
      paper.write("Lease of a flat", .display(26), at: (54, 80))
      paper.paragraph(
        "The rent is paid on the first day of each month. The house is kept clean and dry, and whatever breaks is "
          + "mended within two weeks. Nobody keeps anything on the stairs, and the garden is for everybody.",
        .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 90), leading: 18)
      if let says { paper.write(says, .plain(11), at: (54, 250)) }
      for (row, name) in ["Landlord", "Tenant", "Tenant", "Tenant"].enumerated() {
        let y = 300 + CGFloat(row) * 60
        paper.line(54, y, 260)
        paper.write(name, .plain(9.5), at: (54, y + 13))
      }
    }
  }

  /// A letter with a rule that no word names, close under its last sentence.
  public static func loneRule() -> Data {
    pdf(1) { paper, _ in
      paper.write("Keys", .display(26), at: (54, 80))
      paper.paragraph(
        "The rent is paid on the first day of each month. The house is kept clean and dry, and whatever breaks is "
          + "mended within two weeks. Nobody keeps anything on the stairs, and the garden is for everybody.",
        .serif(12), in: CGRect(x: 54, y: 110, width: 500, height: 90), leading: 18)
      paper.write("Two keys to the front door and one to the cellar were handed over today.", .serif(12), at: (54, 246))
      paper.line(54, 274, 300)
    }
  }

  /// The last page of a lease of an office, with a line for everybody and the date under each: a witness, the landlord and
  /// three tenants.
  public static func threeTenants() -> Data {
    pdf(1) { paper, _ in
      paper.write("Signatures", .display(26), at: (54, 80))
      paper.paragraph(
        "By signing below, everybody agrees to this lease and to what was added to it.", .serif(12),
        in: CGRect(x: 54, y: 100, width: 500, height: 30), leading: 18)
      for (row, name) in ["Witness (if required)", "Landlord", "Tenant", "Tenant", "Tenant"].enumerated() {
        let y = 190 + CGFloat(row) * 76
        paper.line(54, y, 440)
        paper.write(name, .plain(10), at: (54, y + 12))
        paper.line(54, y + 38, 440)
        paper.write("Date (mm/dd/yyyy)", .plain(10), at: (54, y + 50))
      }
    }
  }

  /// Three lines that only ask for a signature.
  public static func unnamed() -> Data {
    pdf(3) { paper, number in
      paper.write("Part \(number)", .display(26), at: (54, 80))
      toSign(paper, 300, "Signature")
    }
  }

  /// A tax form with one line to sign, and the date on the same line.
  public static func taxForm() -> Data {
    pdf(1) { paper, _ in
      paper.write("Request for a number", .display(26), at: (54, 80))
      for (y, name) in [(140.0, "Name"), (180, "Address"), (220, "City")] {
        paper.line(54, y, 400)
        paper.write(name, .plain(9.5), at: (54, y + 12))
      }
      paper.write("Signature of U.S. person ▶", .plain(9.5), at: (54, 300))
      paper.line(190, 302, 200)
      paper.write("Date ▶", .plain(9.5), at: (400, 300))
      paper.line(436, 302, 110)
    }
  }

  /// A line to sign with its name under it, and one for the date beside it.
  private static func toSign(_ paper: Paper, _ y: CGFloat, _ name: String) {
    paper.line(54, y, 260)
    paper.write(name, .plain(9.5), at: (54, y + 13))
    paper.line(370, y, 150)
    paper.write("Date", .plain(9.5), at: (370, y + 13))
  }
}
