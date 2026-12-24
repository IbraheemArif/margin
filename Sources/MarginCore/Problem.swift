import Foundation

/// Everything that can go wrong with a file or a copy, in words the window can show as they are. That
/// there is no copy then is said over them.
public enum Problem: LocalizedError, Equatable {
  case unreadable
  case fileTooLarge
  case locked
  case wrongPassword
  case restricted
  case tooManyPages
  case unusablePage(Int)
  case unreadablePicture
  case pictureTooLarge
  case unusableMark
  case tooManyMarks
  case marksWouldShift
  case lastPage
  case nothingToExport
  case tooManyPagesToBlackOut
  case tooLargeToBlackOut(Int)
  case pageFailed(Int)
  case copyFailed
  case wouldReplaceSource
  case savedByNewerVersion
  case savedWorkDamaged
  case savedWorkTooLarge
  case missingSource(String)
  case missingPicture
  case workDoesNotFit

  public var errorDescription: String? {
    switch self {
    case .unreadable:
      "This file can't be read as a PDF or a picture. It may be damaged, empty or something else."
    case .fileTooLarge:
      "This file is too large. The limit is \(Limits.fileBytes / 1_000_000) MB."
    case .locked:
      "This PDF is locked. Type its password to open it."
    case .wrongPassword:
      "That password doesn't open this PDF. Check it and try again."
    case .restricted:
      "Whoever made this PDF doesn't allow it to be changed or copied, so it can't be edited here."
    case .tooManyPages:
      "That is too many pages. The limit is \(Limits.pages.formatted()) pages altogether."
    case .unusablePage(let number):
      "Page \(number) is damaged or has a size that can't be used, so the file wasn't opened."
    case .unreadablePicture:
      "This picture can't be read. It may be damaged, empty or something else."
    case .pictureTooLarge:
      "This picture is too large. The limit is \(Limits.pictureFilePixels / 1_000_000) megapixels."
    case .unusableMark:
      "That mark couldn't be placed on the page. Please draw it again."
    case .tooManyMarks:
      "There are too many marks on this page. The limit is \(Limits.marksPerPage)."
    case .marksWouldShift:
      "The marks on this page would no longer be in the right place. Remove them first."
    case .lastPage:
      "One page has to stay, or there would be nothing to send."
    case .nothingToExport:
      "There are no pages to export."
    case .tooManyPagesToBlackOut:
      "With something blacked out, a copy can have up to \(Limits.blackoutPages) pages. Leave some out, or save a few of them by themselves."
    case .tooLargeToBlackOut(let number):
      "Page \(number) is too large for a copy with something blacked out. Leave it out, and the others can go."
    case .pageFailed(let number):
      "Page \(number) couldn't be drawn."
    case .copyFailed:
      "macOS couldn't finish the PDF."
    case .wouldReplaceSource:
      "That is one of the files you opened. Choose another name so the original stays as it is."
    case .savedByNewerVersion:
      "Your work on this document was saved by a newer version of the app. Update to open it."
    case .savedWorkDamaged:
      "Your work on this document can't be read. The original file is as it was."
    case .savedWorkTooLarge:
      "There is too much work on this document to keep. Send a copy, or undo something."
    case .missingSource(let name):
      "“\(name)” is needed to bring your work back, and it isn't there or has changed."
    case .missingPicture:
      "A picture you added is needed to bring your work back, and it isn't there or has changed."
    case .workDoesNotFit:
      "None of the pages you meant to send are in this PDF any more, so your marks can't be brought."
    }
  }
}
