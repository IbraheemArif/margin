import Foundation

extension Words {
  static let englishIndex = Index(
    contents: "Contents", marks: "Your notes", found: "Found", close: "Close",
    noContents: "This PDF has no table of contents. Bookmark a page and it is listed here.",
    noMarks: "Nothing marked yet. Select some words, then press Highlight or Note.",
    addBookmark: "Bookmark this page", removeBookmark: "Remove bookmark",
    removeBookmarkFrom: { "Remove bookmark from page \($0)" },
    comment: { author, date in
      let isThisYear = date.map { Calendar.current.isDate($0, equalTo: .now, toGranularity: .year) } ?? false
      let style = Date.FormatStyle(locale: Locale(identifier: "en_CA")).month(.wide).day()
      let day = date?.formatted(isThisYear ? style : style.year())
      return [author, day ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    },
    copyAll: "Copy all",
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
