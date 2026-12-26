import Foundation

extension Words {
  static let englishBar = Bar(
    saved: "Saved",
    saving: "Saving…",
    notSaved: "Not saved",
    notOnThisMac: "Only until you quit",
    send: "Send a copy",
    find: "Find",
    findInDocument: "Find in this document",
    next: "Next",
    previous: "Previous",
    closeFind: "Close find",
    count: { "\($0) of \($1)" },
    countSoFar: { "\($0) of \($1) so far" },
    countMore: { "\($0) of more than \($1)" },
    nothingFound: "Not found",
    looking: "Looking",
    page: "Page",
    goToPage: "Go to a page…",
    previousPage: "Previous page",
    nextPage: "Next page",
    zoom: "Zoom",
    zoomHelp: "Click for sizes, drag, or type a number. Double-click to fit the window.",
    fitWidth: "Fit the width",
    fitPage: "Fit the page",
    actualSize: "Actual size",
    typeNumber: "Type a number…",
    smaller: "Smaller", larger: "Larger", undo: "Undo", redo: "Redo", pages: "Pages", margin: "Margin",
    sideHelp: { ($1 ? "Hide the " : "Show the ") + $0.lowercased() },
    view: "View", viewHelp: "How the pages are shown", print: "Print", save: "Save…",
    saveHelp: "Save a Copy…", tryAgain: "Try Again")

  static let englishTools = Tools(
    tools: "Tools",
    further: "More tools",
    more: "More",
    names: {
      switch $0 {
      case .select: "Select"
      case .fill: "Fill in"
      case .text: "Add text"
      case .sign: "Sign"
      case .date: "Date"
      case .highlight: "Highlight"
      case .note: "Note"
      case .draw: "Draw"
      case .shapes: "Shapes"
      case .stamp: "Stamp"
      case .editText: "Edit text"
      case .whiteOut: "White out"
      case .blackOut: "Black out"
      case .findPrivate: "Find private"
      }
    },
    hints: {
      switch $0 {
      case .select: "Drag over words to select them. Drag anything you added to move it."
      case .fill: "Click a blank, or press Tab."
      case .text: "Click on the page and type."
      case .sign: "Click where your name should go."
      case .date: "Click where today’s date should go."
      case .highlight: "Drag over words. Where there are none, it draws."
      case .note: "Drag over words, or click beside them, and write. Only you see it."
      case .draw: "Draw on the page. Hold still at the end to tidy a shape."
      case .shapes: "Drag on the page to draw it."
      case .stamp: "Click where it should go."
      case .editText: "Click printed words and change them."
      case .whiteOut: "Drag over what should look empty. It is taken out of the copy."
      case .blackOut: "Drag over what nobody should read. It is taken out of the copy."
      case .findPrivate: "Click a marked place to leave it as it is."
      }
    },
    moments: {
      switch $0 {
      case .nothingAdded: "Drag over words to select them."
      case .selected: "Drag it to move it. Pull a dot to change its size."
      case .severalSelected: "Drag one, and all of them move."
      case .highlight: "Pull a dot to mark more or fewer words."
      case .words: "Pick Highlight, Note or Black out for these words."
      case .typing: "Press Escape when you’re done."
      case .magnifier: "Point at small print to read it larger. Press Escape to put the glass away."
      case .cropping:
        "Pull the frame round what should stay. The rest isn’t in the copy, and you can bring it back."
      }
    },
    whoseLine: "Click the line that is yours.",
    pen: "Pen",
    highlighter: "Highlighter",
    arrow: "Arrow",
    box: "Box",
    circle: "Circle",
    line: "Line",
    star: "Star",
    hexagon: "Hexagon",
    bubble: "Speech bubble",
    lineStyle: "Line and fill",
    whole: "Whole line",
    dashed: "Dashed line",
    fills: {
      [
        "none": "Not filled", "white": "Filled white", "yellow": "Filled yellow", "green": "Filled green",
        "blue": "Filled blue",
      ][$0.rawValue] ?? ""
    },
    shape: "Shape",
    width: "Width",
    thin: "Thin",
    medium: "Medium",
    thick: "Thick",
    colour: "Colour",
    rust: "Rust",
    blue: "Blue",
    black: "Black",
    darkBlue: "Dark blue",
    yellow: "Yellow",
    size: "Size",
    smaller: "Smaller",
    larger: "Larger",
    points: { "\($0) pt" },
    wordsOnly: "Words",
    wordsHelp: "Whole words",
    area: "Area",
    areaHelp: "Any part of the page",
    options: { "Options for \($0)" },
    matchPage: "Match the page",
    matchHelp: "Look like the print beside it: font, size and colour",
    matchForm: "Match the form",
    matchFormHelp: "Answers look like the form: font, size and colour",
    font: "Font", ownFont: "System", moreFonts: "All fonts", style: "Style", bold: "Bold", italic: "Italic",
    alignment: "Alignment",
    alignments: { ["left": "Left", "centre": "Centre", "right": "Right"][$0.rawValue] ?? "" },
    ground: "Background",
    grounds: {
      ["none": "No background", "white": "White", "yellow": "Yellow", "green": "Green", "blue": "Blue"][$0.rawValue]
        ?? ""
    })
}
