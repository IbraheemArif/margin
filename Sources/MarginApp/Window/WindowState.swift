import Foundation
import MarginUI
import Observation

/// What a window shows: nothing yet, a locked file, or a document.
@MainActor
@Observable
final class WindowState {
  enum Phase: Equatable {
    case empty
    /// A file is being read. Only said if it takes a while.
    case opening(String)
    case locked(URL, isWrong: Bool, isOpening: Bool)
    case document

    var isWaiting: Bool { self != .document }
  }

  var phase = Phase.empty
  var model: DocumentModel?
  /// For the empty window, where there is no document to say it.
  var message: MarginMessage?
  var recents: [RecentDocument] = []
  var isFullScreen = false
}
