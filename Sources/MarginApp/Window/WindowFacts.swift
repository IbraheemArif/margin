import CoreGraphics
import MarginCore
import MarginUI

// What a tool for developers writes down about a window while somebody works in it.

extension DocumentWindowController {
  /// What is said in the window just now.
  package var saying: MarginMessage? { state.shown }

  /// What lies over the document and waits for an answer, by name. Nil if nothing does.
  package var openSheet: String? {
    switch state.phase {
    case .locked: return "password"
    case .offering: return "earlier work"
    case .empty, .opening, .document: break
    }
    if state.forgetting != nil { return "forget" }
    guard let model, let sheet = model.sheet else { return nil }
    switch sheet {
    case .lastLook(let look):
      if model.asksForFolder { return "folder for finished PDFs" }
      switch look {
      case .working: return "last look, working"
      case .ready: return "last look, ready"
      case .attention(_, let message, _): return "last look: \(message)"
      case .failed(let message, _, _): return "last look, failed: \(message)"
      }
    case .signature: return "signature pad"
    case .whoSigns: return "who signs here"
    case .forget: return "forget"
    case .goToPage: return "go to page"
    case .revert: return "revert"
    }
  }

  /// A file is being read, or a copy is being made.
  package var isBusy: Bool { state.isOpening || model?.sheet == .lastLook(.working) || model?.isWriting == true }

  /// The page and the place on it, from its top left, that lie under a point of the window, which counts from its bottom
  /// left. Nil beside the paper.
  package func onPaper(_ point: CGPoint) -> (page: Page, number: Int, place: CGPoint)? {
    guard let desk, let model, !model.gridIsOpen else { return nil }
    let place = desk.view.convert(point, from: nil)
    guard let sheet = desk.currentLayout.sheets.first(where: { $0.frame.contains(place) }),
      let index = model.packet.index(of: sheet.id)
    else { return nil }
    let onPage = sheet.onPage(place)
    return (model.packet.pages[index], index + 1, CGPoint(x: onPage.x, y: sheet.size.height - onPage.y))
  }
}
