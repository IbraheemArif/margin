/// Every colour in the design, by name. Views ask `Theme` for a colour instead, so Increase Contrast is respected.
public enum Palette {
  // The greens, from the desk up to what lies over the window.
  public static let desk = Tint(0x182F25)
  public static let deskLit = Tint(0x234636)
  public static let bar = Tint(0x1A3328)
  public static let raised = Tint(0x315B4A)

  /// What the tool in hand lies on, from its top to its foot.
  public static let plate = Tint(0x41735C)
  public static let plateFoot = Tint(0x35604C)

  // Words on green.
  public static let text = Tint(0xF3F5EA)
  public static let soft = Tint(0xB9CBBD)
  /// `soft` is too pale for what lies over the window, which is the brightest green. This is the nearest tone that keeps
  /// the 4.5 rule.
  public static let softOnRaised = Tint(0xC0D1C4)
  public static let faint = Tint(0x93AF9E)
  public static let toolText = Tint(0xDCE8DE)

  // What stands out on green.
  public static let sage = Tint(0xA8CDB4)
  public static let cream = Tint(0xF4F1E4)
  public static let line = Tint(0xE2F0E4)

  // Paper, and what is written on our own sheets.
  public static let paper = Tint(0xFFFEFA)
  public static let paperFoot = Tint(0xEEF1E8)
  public static let ink = Tint(0x16291F)
  public static let paperSoft = Tint(0x52685C)
  public static let paperLine = Tint(0xDDE4DA)
  /// Round a button, at 3 to 1 as everything that one has to see to know what it is.
  public static let paperOutline = Tint(0x8B9788)
  /// Round a key in the help, which nobody presses there.
  static let paperKey = Tint(0xC8D3C8)
  /// Under what is typed.
  public static let signatureLine = Tint(0x84968A)
  /// The line on the pad that a name is written on.
  static let padLine = Tint(0x7F9184)
  /// Round a button at the foot of a sheet.
  static let footOutline = Tint(0x748276)
  /// The same two and `paperLine` with Increase Contrast on.
  static let paperOutlineStrong = Tint(0x748276)
  static let paperLineStrong = Tint(0x8FA294)
  public static let deep = Tint(0x1F4436)
  /// Words on a button on paper or on the margin that can't be pressed now. Under those of a main one lies `deep` at 14%.
  static let dimmed = Tint(0x44594D)

  // The warm sheet at the right of the paper: from the fold to where it lies flat, and what is on it.
  public static let marginEdge = Tint(0xC9C6B4)
  public static let marginNear = Tint(0xDDDAC9)
  public static let margin = Tint(0xE9E6D7)
  static let marginSoft = Tint(0x54675B)
  static let marginHint = Tint(0x586A5E)
  static let marginLink = Tint(0x28664E)
  public static let marginRust = Tint(0xA23F2A)
  static let marginLine = Tint(0xCFCDBA)
  static let marginOutline = Tint(0x748276)
  static let marginBox = Tint(0x748276)
  static let marginSwitch = Tint(0xB9B9A6)

  // Marks people make.
  public static let pencil = Tint(0xB44832)
  public static let pencilOnGreen = Tint(0xE08A6B)
  public static let pen = Tint(0x23324A)
  public static let find = Tint(0x2E7358)
  public static let swatchRust = Tint(0xC4563C)
  public static let swatchBlue = Tint(0x4F74B0)
  public static let swatchBlack = Tint(0x10130F)

  public static let shade = Tint(0x040C09)
  public static let veil = Tint(0x0A1611)
}

extension Tint {
  static let white = Tint(0xFFFFFF)
}
