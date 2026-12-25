import Foundation
import Testing

@testable import MarginCore

/// Everything that can go wrong is said in the words that the buttons use now.
struct WordsWeUseTests {
  /// Each after the other. A new one doesn't compile before it has its place here.
  private static func next(after problem: Problem?) -> Problem? {
    switch problem {
    case nil: .unreadable
    case .unreadable: .fileTooLarge
    case .fileTooLarge: .locked
    case .locked: .wrongPassword
    case .wrongPassword: .restricted
    case .restricted: .tooManyPages
    case .tooManyPages: .unusablePage(2)
    case .unusablePage: .unreadablePicture
    case .unreadablePicture: .pictureTooLarge
    case .pictureTooLarge: .unusableMark
    case .unusableMark: .tooManyMarks
    case .tooManyMarks: .marksWouldShift
    case .marksWouldShift: .lastPage
    case .lastPage: .nothingToExport
    case .nothingToExport: .tooManyPagesToBlackOut
    case .tooManyPagesToBlackOut: .tooLargeToBlackOut(2)
    case .tooLargeToBlackOut: .pageFailed(2)
    case .pageFailed: .copyFailed
    case .copyFailed: .wouldReplaceSource
    case .wouldReplaceSource: .savedByNewerVersion
    case .savedByNewerVersion: .savedWorkDamaged
    case .savedWorkDamaged: .savedWorkTooLarge
    case .savedWorkTooLarge: .missingSource("Lease.pdf")
    case .missingSource: .missingPicture
    case .missingPicture: .workDoesNotFit
    case .workDoesNotFit: nil
    }
  }

  private static func next(after finding: CopyMismatch.Finding?) -> CopyMismatch.Finding? {
    switch finding {
    case nil: .unreadable
    case .unreadable: .pageCount(1, expected: 2)
    case .pageCount: .wrongSize(page: 2)
    case .wrongSize: .wrongPage(2)
    case .wrongPage: .notPictures(page: 2)
    case .notPictures: .heldText("Nora Ellis", page: nil)
    case .heldText(_, page: nil): .heldText("Nora Ellis", page: 2)
    case .heldText: .notBlack(page: 2)
    case .notBlack: .onlyCovered(page: 2)
    case .onlyCovered: .textAtBlack(page: 2)
    case .textAtBlack: .unexpectedText(page: 2)
    case .unexpectedText: .signatureMissing(page: 2)
    case .signatureMissing: .answerMissing(page: 2)
    case .answerMissing: .links(1)
    case .links: .attachments(2)
    case .attachments: .scripts(1)
    case .scripts: .bookmarks
    case .bookmarks: .annotations
    case .annotations: .details
    case .details: .otherVersion
    case .otherVersion: .leftovers
    case .leftovers: nil
    }
  }

  @Test func nothingIsSaidInWordsThatWeNoLongerUse() {
    var said: [String] = []
    var problem: Problem?
    while let next = Self.next(after: problem) {
      said.append(next.localizedDescription)
      problem = next
    }
    var finding: CopyMismatch.Finding?
    while let next = Self.next(after: finding) {
      said.append(CopyMismatch([next]).localizedDescription)
      finding = next
    }
    #expect(said.count == 46 && !said.contains(""))
    // A page is left out, words are blacked out, and what is looked at before sending is the last look.
    let old = [
      #"\bhold\b.*\bback\b"#, #"\bheld back\b"#, #"\bholding back\b"#, #"\bcover(ed)? it\b"#, #"\bslip\b"#,
      #"\btray\b"#,
    ]
    for sentence in said {
      for words in old {
        #expect(sentence.range(of: words, options: [.regularExpression, .caseInsensitive]) == nil, "\(sentence)")
      }
      #expect(!sentence.contains("Ellis"), "\(sentence)")
      #expect(!sentence.contains("'"), "\(sentence)")
    }
  }
}
