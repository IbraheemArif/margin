import Foundation

extension Words {
  static let englishIndex = Index(
    contents: "Contents", marks: "Your notes", found: "Found", close: "Close",
    noContents: "This PDF brings no table of contents. Bookmarks you add are listed here.",
    noMarks: "Select some words and press Highlight or Note. They are all listed here.",
    addBookmark: "Bookmark this page", removeBookmark: "Remove bookmark", copyAll: "Copy all",
    copied: "Copied.", open: "Contents and notes")

  static let englishSelecting = Selecting(
    noWords: "There are no words on this page.",
    noWordsDetail: "If it is a scan, nothing on it could be read. You can still draw on it.",
    allWords: "All words on this page are selected.",
    unread: { pages, isAll in
      let these = isAll ? (pages.count == 1 ? "this page" : "these pages") : list(pages)
      return "Find can’t read \(these)."
    },
    unreadDetail: { count in
      count == 1
        ? "There are no words on it. It may be a picture." : "There are no words on them. They may be pictures."
    },
    areScans: { pages, isAll in
      let some = list(pages)
      let these =
        isAll ? (pages.count == 1 ? "This page" : "These pages") : some.prefix(1).uppercased() + some.dropFirst()
      return pages.count == 1 ? "\(these) is a scan." : "\(these) are scans."
    },
    areScansDetail: "Words that are hard to read there may have been missed.")
}
