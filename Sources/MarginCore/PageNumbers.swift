// A copy counts its pages from 1. Where only some pages of a document are in it, people know them by
// other numbers: the ones that are written under them. `numbers` has those for each page of the copy.

extension CopyReport {
  public func counted(as numbers: [Int]) -> CopyReport {
    var report = self
    report.searchablePages = searchablePages.map { numbers.number($0) }
    report.signedPages = signedPages.map { numbers.number($0) }
    report.pagesWithInvisibleText = pagesWithInvisibleText.map { numbers.number($0) }
    report.alsoWritten = alsoWritten.map { Words(page: numbers.number($0.page), text: $0.text, part: $0.part) }
    report.unseenText = unseenText.map { Words(page: numbers.number($0.page), text: $0.text) }
    return report
  }
}

extension CopyMismatch {
  public func counted(as numbers: [Int]) -> CopyMismatch {
    func number(_ page: Int) -> Int { numbers.number(page) }
    return CopyMismatch(
      findings.map { finding in
        switch finding {
        case .wrongSize(let page): .wrongSize(page: number(page))
        case .wrongPage(let page): .wrongPage(number(page))
        case .notPictures(let page): .notPictures(page: number(page))
        case .heldText(let text, let page): .heldText(text, page: page.map(number))
        case .notBlack(let page): .notBlack(page: number(page))
        case .onlyCovered(let page): .onlyCovered(page: number(page))
        case .textAtBlack(let page): .textAtBlack(page: number(page))
        case .unexpectedText(let page): .unexpectedText(page: number(page))
        case .signatureMissing(let page): .signatureMissing(page: number(page))
        case .answerMissing(let page): .answerMissing(page: number(page))
        case .unreadable, .pageCount, .links, .attachments, .scripts, .bookmarks, .annotations,
          .details, .otherVersion, .leftovers:
          finding
        }
      }, held: held.mapValues { Held(page: $0.page.map(number), isName: $0.isName) })
  }
}

extension Problem {
  public func counted(as numbers: [Int]) -> Problem {
    switch self {
    case .tooLargeToBlackOut(let page): .tooLargeToBlackOut(numbers.number(page))
    case .pageFailed(let page): .pageFailed(numbers.number(page))
    default: self
    }
  }
}

extension [Int] {
  fileprivate func number(_ page: Int) -> Int { indices.contains(page - 1) ? self[page - 1] : page }
}
