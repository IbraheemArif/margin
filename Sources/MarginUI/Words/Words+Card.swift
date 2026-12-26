import Foundation

extension Words {
  static let englishCard = Card(
    look: "Easier to read", goTo: "Find your way",
    scroll: "Scroll", onePage: "One at a time", twoPages: "Side by side", allPages: "All pages", isOn: "on",
    titles: {
      switch $0 {
      case "lens": "Magnifier"
      case "dark": "Dark paper"
      case "width": "Fit the width"
      case "page": "Fit the page"
      case "contents": "Contents"
      case "notes": "Your notes"
      case "goTo": "Go to a page…"
      default: nil
      }
    },
    details: {
      switch $0 {
      case "lens": "A glass over small print"
      case "dark": "Easier on the eyes at night"
      case "width": "Pages as wide as the window"
      case "page": "A whole page at once"
      case "contents": "Chapters and bookmarks"
      case "notes": "Highlights and notes"
      case "bookmark": "To come back here later"
      case "goTo": "By its number"
      default: nil
      }
    })

  static let englishLabels = Labels(
    numbers: "Page numbers", numbersTool: "Numbers", numbersHelp: "Put a number on every page",
    watermarkHelp: "Put a pale word across every page",
    numbersHint: "Choose at the right how the numbers look. Cancel leaves your pages as they were.",
    watermarkHint: "Choose at the right how the watermark looks. Cancel leaves your pages as they were.",
    watermark: "Watermark", usualWord: "DRAFT",
    detail: "The pages show how it will look.", format: "Number",
    formats: { format, count in
      switch format {
      case .plain: "1, 2, 3"
      case .page: "Page 1"
      case .ofAll: "1 of \(count)"
      case .pageOfAll: "Page 1 of \(count)"
      case .slash: "1/\(count)"
      case .dashes: "– 1 –"
      case .romanLower: "i, ii, iii"
      case .romanUpper: "I, II, III"
      case .letters: "a, b, c"
      }
    },
    example: { format, count in
      switch format {
      case .page: "Page 1"
      case .pageOfAll: "Page 1 of \(count)"
      default: "1"
      }
    },
    pattern: { format in
      switch format {
      case .plain, .romanLower, .romanUpper, .letters: "{n}"
      case .page: "Page {n}"
      case .ofAll: "{n} of {total}"
      case .pageOfAll: "Page {n} of {total}"
      case .slash: "{n}/{total}"
      case .dashes: "– {n} –"
      }
    }, own: "Your own words", wordsName: "Words",
    number: "number", lastNumber: "last number",
    hasNumbers: "These pages already have numbers printed on them.", more: "More choices", isOpen: "Open",
    isClosed: "Closed", angle: "Angle",
    across: "Slanted", straight: "Level", strength: "Strength",
    strengths: {
      switch $0 {
      case .faint: "Faint"
      case .pale: "Pale"
      case .strong: "Strong"
      }
    }, place: "Where", side: "Side",
    edges: {
      switch $0 {
      case .top: "Top"
      case .middle: "Middle"
      case .bottom: "Bottom"
      }
    },
    sides: {
      switch $0 {
      case .left: "Left"
      case .centre: "Centre"
      case .right: "Right"
      case .outside: "Outside"
      case .inside: "Inside"
      }
    }, distance: "From edge", nearer: "Nearer to the edge", further: "Further from the edge",
    millimetres: "mm", inches: "in", pages: "Pages",
    pageKinds: {
      switch $0 {
      case .all: "All"
      case .allButFirst: "All but the first"
      case .range: "Some pages"
      case .odd: "Odd pages"
      case .even: "Even pages"
      }
    }, from: "From", to: "to", toName: "To", start: "First number",
    countLeftOut: "Count pages that are left out", font: "Font", matchPage: "Match the page", macFont: "System",
    size: "Size", points: { "\(Double($0).formatted(.number.precision(.fractionLength(0...1)))) pt" },
    fits: "As large as fits", colour: "Colour", bold: "Bold", ground: "White behind it, for scans",
    add: { $0 == 1 ? "Add to 1 page" : "Add to \($0) pages" },
    change: { $0 == 1 ? "Change 1 page" : "Change \($0) pages" }, removeNumbers: "Remove page numbers",
    removeWatermark: "Remove watermark")
}
