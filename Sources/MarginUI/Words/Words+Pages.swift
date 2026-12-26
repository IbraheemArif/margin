import Foundation

extension Words {
  static let englishPages = Pages(
    pages: "Pages",
    page: { "Page \($0)" },
    current: "the page you are on",
    chosen: "chosen",
    choose: "Choose",
    drawing: "not drawn yet",
    moveUp: "Move up",
    moveDown: "Move down",
    carried: { $0 == 1 ? "1 page" : "\($0) pages" },
    adding: { "Adding " + names($0) },
    notAdded: { names($0) + " can’t be added." },
    notAddedBecause: { "\(names($0)): \($1)" },
    lockedDetail: "Open it by itself, and send yourself a copy without a password.",
    add: "Add",
    addHelp: "Add pages",
    blank: "Blank page",
    fromFile: "From a file…",
    straighten: "Straighten",
    isCrooked: "This page is crooked",
    isCrookedInShort: "Crooked",
    straightening: { "Straightening page \($0) of \($1)" },
    lookingForCrooked: { "Looking for crooked pages, \($0) of \($1)" },
    straightened: { $0 == 1 ? "The page is straight now." : "\($0) pages are straight now." },
    isStraight: { $0 == 1 ? "This page is straight already." : "These pages are straight already." },
    notStraightened: { pages in
      let some = list(pages)
      return some.prefix(1).uppercased() + some.dropFirst() + " couldn’t be straightened."
    },
    hasNoLines: "There aren’t enough lines of text on it to tell which way is straight.",
    notDrawn: "macOS couldn’t draw it.",
    moreCrooked: { $0 == 1 ? "One more page is crooked." : "\($0) more pages are crooked." },
    othersCrooked: "Other pages are crooked too.",
    tooFewLines: { pages in
      let some = pages.count > 3 ? "\(pages.count) pages" : list(pages)
      return some.prefix(1).uppercased() + some.dropFirst()
        + (pages.count == 1 ? " has too few lines to tell." : " have too few lines to tell.")
    },
    noOtherCrooked: "No other crooked pages were found.",
    nothingElseCrooked: "Nothing else is crooked.",
    straightenThem: "Straighten them",
    crop: "Crop…",
    cropThis: "Crop this page",
    cropAll: { "Crop all \($0) pages" },
    removeCrop: "Remove Crop",
    glance: "All pages at a glance",
    all: "All pages",
    allCount: { count, leftOut in
      (count == 1 ? "1 page" : "\(count) pages") + (leftOut == 0 ? "" : ", \(leftOut) left out")
    },
    chosenPages: { count in
      count == 0 ? "Hold ⌘ and click to choose pages." : count == 1 ? "1 page chosen" : "\(count) pages chosen"
    },
    clickAmongAll: { $0 ? "Hold ⌘ and click to choose more." : "Click a page to go to it." },
    turn: "Turn",
    delete: "Delete",
    more: "More",
    turnThese: { $0 > 1 ? "Turn \($0) pages" : "Turn" },
    leaveOutThese: { $0 > 1 ? "Leave out \($0) pages" : "Leave out" },
    leaveOutHelp: { $0 > 1 ? "Leave these \($0) pages out of the copy" : "Leave this page out of the copy" },
    deleteThese: { $0 > 1 ? "Delete \($0) pages" : "Delete" },
    onPage: { "\($0), page \($1)" },
    leftOut: "Left out of the copy",
    leftOutCount: { "\($0) left out" },
    leftOutGo: "Go to what is left out of the copy",
    leftOutNote: "Still in your document. Point at one to put it back.",
    chosenCount: { "\($0) chosen" },
    letGo: "Let go of the chosen pages")
}
