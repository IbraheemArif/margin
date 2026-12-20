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
  /// A file is being read, and no sheet asks for anything.
  var isOpening: Bool { if case .opening = phase { true } else { false } }
  var model: DocumentModel?
  var recents: [RecentDocument] = []
  /// False for the moment in which they are looked for. Nobody who has some is taken for somebody new then.
  var knowsRecents = true
  var isFullScreen = false
  /// What hangs from the bar just now.
  var card: OpenCard? { didSet { if card?.card != oldValue?.card { (lit, keyedAt) = (nil, nil) } } }
  /// The thing on it that the pointer or the keys are at. They share one light.
  var lit: CardItem.ID?
  /// Where the pointer rested when a key moved the light.
  @ObservationIgnored var keyedAt: CGPoint?
  /// Where the words are that the cards hang from.
  @ObservationIgnored var words: [BarCard: CGFloat] = [:]
  /// Work that the person wants to forget without opening it, because its file is gone.
  var forgetting: KeptDocument?

  // MARK: Saying something

  /// What isn't about the open document, one after another.
  private(set) var notices: [Notice] = []
  var message: MarginMessage? { notices.first?.message }

  func say(_ notice: Notice) {
    if let index = notices.firstIndex(where: { $0.message.id == notice.message.id }) {
      notices[index] = notice
    } else {
      notices.append(notice)
    }
  }

  func unsay(_ id: String) { notices.removeAll { $0.message.id == id } }
  /// Another file is opened here, so nothing about the last one is of interest any more.
  func unsayOpening() { notices.removeAll { !$0.isAboutEverything } }

  /// One message at a time: what just happened to the document, then a question about it, and then
  /// anything else.
  var shown: MarginMessage? { model?.message ?? model?.question?.message() ?? message }

  /// The same for the one that is shown.
  func endShown(_ answer: MarginMessage.Answer?) {
    if let model, model.message != nil {
      model.endMessage(answer)
    } else if let model, model.question != nil {
      model.endQuestion(answer)
    } else {
      endMessage(answer)
    }
  }

  /// The message was closed, or one of its buttons was pressed.
  func endMessage(_ answer: MarginMessage.Answer?) {
    guard !notices.isEmpty else { return }
    let notice = notices.removeFirst()
    if let answer { notice.onAnswer(answer) }
  }
}
