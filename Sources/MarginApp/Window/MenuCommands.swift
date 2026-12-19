import AppKit
import MarginCore
import MarginUI

// What the menu bar does in a window, and when it can.

extension DocumentWindowController: NSMenuItemValidation {
  public func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let action = item.action else { return true }
    // Nothing under one of our sheets changes while it is open.
    guard let model, let desk, model.sheet == nil else { return false }
    switch action {
    case #selector(chooseTool(_:)):
      item.state = model.tool == Self.tool(item) ? .on : .off
      return true
    case #selector(putDownTool(_:)): return model.tool != nil
    // While it is being asked which work this is, nothing is kept that could be forgotten.
    case #selector(forgetDocument(_:)): return model.saver.document != nil
    case #selector(chooseShape(_:)):
      let shape = DrawShape.allCases.indices.contains(item.tag) ? DrawShape.allCases[item.tag] : nil
      item.state = model.tool == .draw && model.options.draw.shape == shape ? .on : .off
      return true
    case #selector(duplicateMark(_:)): return model.selected.map { $0.mark.answer == nil } ?? false
    case #selector(delete(_:)): return model.selectedMark != nil
    case #selector(findNext(_:)), #selector(findPrevious(_:)): return model.currentFound != nil
    case #selector(nextBlank(_:)), #selector(previousBlank(_:)): return !model.allBlanks.isEmpty
    case #selector(useSuggestion(_:)): return activeSuggestion != nil
    case #selector(holdBackPages(_:)):
      return !model.chosenPages.isEmpty && model.chosenPages.count < model.packet.pages.count
    case #selector(putBackLast(_:)): return !model.packet.heldBack.isEmpty
    case #selector(straighten(_:)):
      return model.engines.pages.canStraighten && model.chosenPages.count == 1
    case #selector(useOriginal(_:)):
      return model.chosenPages.contains { model.page($0)?.hasOriginal == true }
    case #selector(nextPage(_:)): return model.currentPage != model.packet.pages.last?.id
    case #selector(previousPage(_:)): return model.currentPage != model.packet.pages.first?.id
    case #selector(fitWidth(_:)):
      item.state = desk.rule == .width ? .on : .off
      return true
    case #selector(fitPage(_:)):
      item.state = desk.rule == .page ? .on : .off
      return true
    default: return true
    }
  }

  private static func tool(_ item: NSMenuItem) -> TrayTool? {
    TrayTool.allCases.indices.contains(item.tag) ? TrayTool.allCases[item.tag] : nil
  }

  private var activeSuggestion: BlankPlace? {
    guard let model, let place = model.activeBlank, let blank = model.blank(at: place),
      model.suggestion(for: blank, at: place) != nil
    else { return nil }
    return place
  }

  // MARK: File

  @objc func insertPages(_ sender: Any?) { chooseFilesToInsert() }
  @objc public func sendCopy(_ sender: Any?) { model?.send(aim: .send) }
  @objc public func saveCopy(_ sender: Any?) { model?.send(aim: .save) }
  @objc func forgetDocument(_ sender: Any?) { model?.askToForget() }

  // MARK: Edit

  @objc func duplicateMark(_ sender: Any?) { model?.duplicateSelected() }
  @objc func delete(_ sender: Any?) { model?.deleteSelected() }
  /// All pages, unless someone is typing: then the text view takes it.
  public override func selectAll(_ sender: Any?) {
    model.map { $0.select(pages: Set($0.packet.pages.map(\.id))) }
  }
  @objc func find(_ sender: Any?) { model?.openFind() }
  @objc func findNext(_ sender: Any?) { model?.findStep(.next) }
  @objc func findPrevious(_ sender: Any?) { model?.findStep(.previous) }

  // MARK: View

  @objc func actualSize(_ sender: Any?) { desk?.setZoom(1, isGentle: true) }
  @objc func zoomIn(_ sender: Any?) { desk?.stepZoom(up: true) }
  @objc func zoomOut(_ sender: Any?) { desk?.stepZoom(up: false) }
  @objc func fitWidth(_ sender: Any?) { desk?.fit(.width) }
  @objc func fitPage(_ sender: Any?) { desk?.fit(.page) }

  // MARK: Tools

  @objc func chooseTool(_ sender: NSMenuItem) { model?.choose(Self.tool(sender)) }
  @objc func putDownTool(_ sender: Any?) { model?.choose(nil) }

  @objc func chooseShape(_ sender: NSMenuItem) {
    guard let model, DrawShape.allCases.indices.contains(sender.tag) else { return }
    model.choose(.draw)
    var options = model.options
    options.draw.shape = DrawShape.allCases[sender.tag]
    model.setOptions(options)
  }

  @objc func nextBlank(_ sender: Any?) { model?.goToNextBlank() }
  @objc func previousBlank(_ sender: Any?) { model?.goToNextBlank(backwards: true) }
  @objc func useSuggestion(_ sender: Any?) {
    if let activeSuggestion { model?.useSuggestion(at: activeSuggestion) }
  }

  // MARK: Pages

  @objc func turnRight(_ sender: Any?) { model.map { $0.turnPages($0.chosenPages) } }
  @objc func turnLeft(_ sender: Any?) {
    model.map { $0.turnPages($0.chosenPages, by: QuarterTurn(3)) }
  }
  @objc func straighten(_ sender: Any?) { model?.chosenPages.first.map { model?.straighten($0) } }
  @objc func useOriginal(_ sender: Any?) { model.map { $0.useOriginals($0.chosenPages) } }
  @objc func movePagesUp(_ sender: Any?) { model?.moveChosenPages(by: -1) }
  @objc func movePagesDown(_ sender: Any?) { model?.moveChosenPages(by: 1) }
  @objc func holdBackPages(_ sender: Any?) { model.map { $0.holdBack($0.chosenPages) } }
  @objc func putBackLast(_ sender: Any?) { model?.putBackLast() }
  @objc func nextPage(_ sender: Any?) { model?.goToPage(after: 1) }
  @objc func previousPage(_ sender: Any?) { model?.goToPage(after: -1) }
}

extension DocumentModel {
  func askToForget() {
    endTyping()
    sheet = .forget
  }

  func moveChosenPages(by step: Int) {
    let chosen = chosenPages
    guard let first = chosen.first, let index = packet.index(of: first) else { return }
    let before = packet.pages[..<index].count { !chosen.contains($0.id) }
    let gap = min(max(before + step, 0), packet.pages.count - chosen.count)
    movePages(chosen, to: gap)
  }

  func putBackLast() {
    guard let last = packet.heldBack.last else { return }
    putBack(last.id)
  }

  func useOriginals(_ pages: [Page.ID]) {
    change(moves: true) { packet in
      for page in pages { try packet.restoreOriginal(of: page) }
    }
  }
}
