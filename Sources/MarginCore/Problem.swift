import Foundation

/// Everything that can go wrong with a file or a copy, in words the window can show as they are.
public enum Problem: LocalizedError, Equatable {
  case unreadable
  case fileTooLarge
  case locked
  case restricted
  case tooManyPages
  case unusablePage(Int)
  case unusableMark
  case lastPage
  case nothingToExport
  case tooManyPagesToBlackOut
  case cannotBlackOutCroppedOrTurned(Int)
  case tooLargeToBlackOut(Int)
  case pageFailed(Int)
  case copyFailed
  case wouldReplaceSource

  public var errorDescription: String? {
    switch self {
    case .unreadable:
      "This file can't be read as a PDF. It may be damaged, empty or something else."
    case .fileTooLarge:
      "This file is too large. The limit is \(Limits.fileBytes / 1_000_000) MB."
    case .locked:
      "This PDF needs a password to open. Locked files aren't supported yet."
    case .restricted:
      "Whoever made this PDF doesn't allow it to be changed or copied, so it can't be edited here."
    case .tooManyPages:
      "That is too many pages. The limit is \(Limits.pages) pages altogether."
    case .unusablePage(let number):
      "Page \(number) is damaged or has a size that can't be used, so the file wasn't opened."
    case .unusableMark:
      "That mark couldn't be placed on the page. Please draw it again."
    case .lastPage:
      "This is the only page, so it can't be removed."
    case .nothingToExport:
      "There are no pages to export."
    case .tooManyPagesToBlackOut:
      "Blacking out works on up to \(Limits.blackoutPages) pages at a time. Nothing was saved."
    case .cannotBlackOutCroppedOrTurned(let number):
      "Page \(number) is cropped or turned. Blacking out only works on upright, uncropped pages so far. Nothing was saved."
    case .tooLargeToBlackOut(let number):
      "Page \(number) is too large to black out. Nothing was saved."
    case .pageFailed(let number):
      "Page \(number) couldn't be drawn. Nothing was saved."
    case .copyFailed:
      "The copy couldn't be made. Nothing was saved."
    case .wouldReplaceSource:
      "That is one of the files you opened. Choose another name so the original stays as it is."
    }
  }
}
