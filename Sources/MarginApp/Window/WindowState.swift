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
    /// There is earlier work on the PDF, and nobody has said yet whether to go on with it.
    case offering([WorkOffer], isOpening: Bool)
    case document

    var isWaiting: Bool { self != .document }
  }

  var phase = Phase.empty
  /// A file is being read, and no sheet asks for anything.
  var isOpening: Bool { if case .opening = phase { true } else { false } }
  var model: DocumentModel? {
    didSet {
      guard model !== oldValue else { return }
      // What is said about a document goes with it.
      messages.unsay(where: \.isOfDocument)
      oldValue?.speak(in: Messages())
      model?.speak(in: messages)
    }
  }
  var recents: [RecentDocument] = []
  /// False for the moment in which they are looked for. Nobody who has some is taken for somebody new then.
  var knowsRecents = true
  var isFullScreen = false
  var size = Measure.openingWindow
  /// Where the bars end and the desk begins, from the top of the window.
  var deskTop = Measure.bar
  /// How large the person has text on their Mac, as the toolbar heard it.
  var textScale: CGFloat = 1
  /// How large everything in the toolbar is. Nil while there is none: without a document nothing could be done with it.
  var toolbar: ToolbarMeasure? { model == nil ? nil : toolbarOfDocuments }
  /// How large it is as soon as there is one.
  var toolbarOfDocuments: ToolbarMeasure { ToolbarMeasure(window: size, textScale: textScale) }
  /// What Undo and Redo would do now, as the menu says it.
  var undo = BarStep(Words.current.bar.undo)
  var redo = BarStep(Words.current.bar.redo)
  /// Where the card with the ways to look at the pages hangs, from the left of the window, while it is open.
  var card: CGFloat? { didSet { if (card == nil) != (oldValue == nil) { (lit, keyedAt) = (nil, nil) } } }
  /// The thing on it that the pointer or the keys are at. They share one light.
  var lit: CardItem.ID?
  /// Where the pointer rested when a key moved the light.
  @ObservationIgnored var keyedAt: CGPoint?
  /// Where the sign is that it hangs from.
  @ObservationIgnored var viewIsAt: CGFloat = 0
  /// One of our sheets lies over the window, and nothing under it is for anybody now.
  var isCovered: Bool {
    switch phase {
    case .locked, .offering: return true
    case .empty, .opening, .document: break
    }
    return model?.sheet != nil || forgetting != nil
  }
  /// Work that the person wants to forget without opening it, because its file is gone.
  var forgetting: KeptDocument?

  @ObservationIgnored let messages = Messages()
  var shown: MarginMessage? { messages.shown?.message }

  /// Another file is opened here, so nothing about the last one is of interest any more.
  func unsayOpening() { messages.unsay { !$0.isAboutEverything } }
}
