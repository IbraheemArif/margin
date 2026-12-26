import AppKit
import MarginCore
import MarginUI

// What the menu bar does in a window, and when it can.

extension DocumentWindowController: NSMenuItemValidation {
  public func validateMenuItem(_ item: NSMenuItem) -> Bool {
    (window as? DocumentWindow)?.mayDo { canDo(item) } ?? canDo(item)
  }

  private func canDo(_ item: NSMenuItem) -> Bool {
    guard let action = item.action else { return true }
    // Several files can also be a new document.
    if action == #selector(joinFiles(_:)), model == nil { return isFree && !hasPanel && state.forgetting == nil }
    // Also while something else has the window, or there would be no end to it.
    if action == #selector(stopSpeaking(_:)) { return voice.isSpeaking }
    // Nothing under one of our sheets changes while it is open.
    guard let model, let desk, model.sheet == nil else { return false }
    if model.picking != nil, Self.changesPages.contains(action) { return false }
    switch action {
    case #selector(chooseTool(_:)):
      item.state = Self.tool(item).map(ToolbarPlace.tool) == model.litPlace ? .on : .off
      return true
    case #selector(pickPages(_:)):
      item.state = model.picking == nil ? .off : .on
      return true
    case #selector(switchPages(_:)):
      item.title = model.pagesAreSeen ? Words.current.menus.hidePages : Words.current.menus.showPages
      return true
    case #selector(switchMargin(_:)):
      item.title = model.marginIsOpen ? Words.current.menus.hideMargin : Words.current.menus.showMargin
      return true
    case #selector(switchYours(_:)):
      item.title = model.yoursIsOpen ? Words.current.menus.hideYours : Words.current.menus.showYours
      return true
    // While it is being asked which work this is, nothing is kept that could be forgotten.
    case #selector(forgetDocument(_:)): return model.saver.document != nil
    case #selector(revertToOriginal(_:)): return model.canRevert && !model.isReverting && model.picking == nil
    case #selector(chooseShape(_:)):
      item.state = model.litTool == .shapes && model.inHand.draw.shape == Self.shape(item) ? .on : .off
      return true
    case #selector(chooseStamp(_:)):
      item.state = model.litTool == .stamp && model.lastStamp == Self.stamp(item) ? .on : .off
      return true
    case #selector(printDocument(_:)): return !hasPanel
    case #selector(duplicateMark(_:)): return !model.movableMarks.isEmpty
    case #selector(delete(_:)): return !model.selectedMarks.isEmpty
    case #selector(copy(_:)): return canCopy
    case #selector(cut(_:)): return canCut
    case #selector(paste(_:)): return canPaste
    case #selector(highlightWords(_:)): return model.hasSelectedWords
    case #selector(startSpeaking(_:)): return model.hasWordsToSpeak
    case #selector(findNext(_:)), #selector(findPrevious(_:)): return model.canFindMore
    case #selector(nextBlank(_:)), #selector(previousBlank(_:)): return !model.blankPages.isEmpty
    case #selector(useSuggestion(_:)): return activeSuggestion != nil
    case #selector(turnRight(_:)):
      item.title = Words.current.menus.turnRight(model.chosenPages.count)
      return true
    case #selector(turnLeft(_:)):
      item.title = Words.current.menus.turnLeft(model.chosenPages.count)
      return true
    case #selector(movePagesUp(_:)):
      item.title = Words.current.menus.moveUp(model.chosenPages.count)
      return true
    case #selector(movePagesDown(_:)):
      item.title = Words.current.menus.moveDown(model.chosenPages.count)
      return true
    case #selector(holdBackPages(_:)):
      item.title = Words.current.menus.leaveOut(model.chosenPages.count)
      return !model.chosenPages.isEmpty && model.chosenPages.count < model.packet.pages.count
    case #selector(deletePages(_:)):
      item.title = Words.current.menus.deletePages(model.chosenPages.count)
      return !model.chosenPages.isEmpty && model.chosenPages.count < model.packet.pages.count
    case #selector(addBlankPage(_:)): return true
    case #selector(addRemark(_:)): return true
    case #selector(copyAllMarks(_:)): return model.known.totals.withOwn > 0
    case #selector(toggleBookmark(_:)):
      item.title = model.isBookmarked ? Words.current.menus.removeBookmark : Words.current.menus.addBookmark
      return true
    case #selector(showContents(_:)), #selector(showMarks(_:)): return true
    case #selector(toggleDarkPaper(_:)):
      item.state = DarkPaper.isOn ? .on : .off
      return true
    case #selector(toggleGrid(_:)):
      item.state = model.gridIsOpen ? .on : .off
      return true
    case #selector(toggleBold(_:)):
      item.state = model.writesLetters && model.options.text.isBold ? .on : .off
      return model.writesLetters
    case #selector(toggleItalic(_:)):
      item.state = model.writesLetters && model.options.text.isItalic ? .on : .off
      return model.writesLetters
    case #selector(showWholePage(_:)): return model.chosenPages.contains { model.page($0)?.isTrimmed == true }
    case #selector(toggleLens(_:)):
      item.state = desk.lensIsOpen ? .on : .off
      return true
    case #selector(editWords(_:)): return model.canRewrite
    case #selector(copyAsTable(_:)): return model.hasSelectedWords
    case #selector(splitFile(_:)): return model.packet.pages.count > 1 && model.splitting == nil
    case #selector(showOnePage(_:)):
      item.state = model.columns == 1 && !model.isPaged ? .on : .off
      return true
    case #selector(showPageByPage(_:)):
      item.state = model.isPaged ? .on : .off
      return true
    case #selector(showTwoPages(_:)):
      item.state = model.columns == 2 ? .on : .off
      return model.packet.pages.count > 1
    case #selector(putBackLast(_:)): return model.lastHeldBack != nil
    case #selector(savePages(_:)):
      item.title = Words.current.menus.savePages(model.chosenPages.count)
      return !model.chosenPages.isEmpty
    case #selector(straighten(_:)):
      return model.engines.pages.canStraighten && !model.chosenPages.isEmpty
    case #selector(useOriginal(_:)):
      return model.chosenPages.contains { model.page($0)?.hasOriginal == true }
    case #selector(nextPage(_:)): return model.currentPage != model.packet.pages.last?.id
    case #selector(askForPage(_:)): return model.packet.pages.count > 1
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

  /// What is done with the chosen pages. While pages are picked for a new PDF none of it can be meant: the document stays
  /// as it is, and nobody could tell which pages it would be about.
  private static let changesPages: Set<Selector> = [
    #selector(turnRight(_:)), #selector(turnLeft(_:)), #selector(movePagesUp(_:)), #selector(movePagesDown(_:)),
    #selector(straighten(_:)), #selector(useOriginal(_:)), #selector(showWholePage(_:)), #selector(holdBackPages(_:)),
    #selector(deletePages(_:)), #selector(addBlankPage(_:)), #selector(savePages(_:)),
  ]

  private static func tool(_ item: NSMenuItem) -> ToolbarTool? { one(item, of: ToolbarTool.allCases) }
  private static func shape(_ item: NSMenuItem) -> DrawShape? { one(item, of: DrawShape.shapes) }
  private static func stamp(_ item: NSMenuItem) -> String? { one(item, of: Words.current.shelf.stampWords) }
  private static func one<Thing>(_ item: NSMenuItem, of all: [Thing]) -> Thing? {
    all.indices.contains(item.tag) ? all[item.tag] : nil
  }

  private var activeSuggestion: BlankPlace? {
    // While going through it goes on as well, also where nothing is proposed.
    if let model, model.goingThrough != nil { return model.isAtLastStop ? nil : model.activeBlank }
    guard let model, let place = model.activeBlank, let blank = model.blank(at: place),
      model.suggestion(for: blank, at: place) != nil
    else { return nil }
    return place
  }

  // MARK: File

  @objc func insertPages(_ sender: Any?) { chooseFilesToInsert() }
  @objc func splitFile(_ sender: Any?) { chooseHowToSplit() }
  @objc func compareFile(_ sender: Any?) { chooseFileToCompare() }
  @objc func joinFiles(_ sender: Any?) { chooseFilesToJoin() }
  // With pages picked they are about those, or somebody would send all of the document and mean three pages of it.
  @objc public func sendCopy(_ sender: Any?) { model.map { $0.send(aim: .send, only: $0.pagesPicked) } }
  @objc public func saveCopy(_ sender: Any?) { model.map { $0.send(aim: .save, only: $0.pagesPicked) } }
  @objc func printDocument(_ sender: Any?) { model.map { $0.send(aim: .print, only: $0.pagesPicked) } }
  @objc func forgetDocument(_ sender: Any?) { model?.askToForget() }

  // MARK: Edit

  @objc func duplicateMark(_ sender: Any?) { model?.duplicateSelected() }
  @objc func delete(_ sender: Any?) { model?.deleteSelected() }
  /// All words of the page, or all pages while the keyboard is among the small ones. Someone who types has
  /// it from the text view.
  public override func selectAll(_ sender: Any?) {
    guard let model else { return }
    if model.picking != nil {
      model.pickAll()
    } else if stage?.isAmongPages == true {
      model.select(pages: Set(model.packet.pages.map(\.id)))
    } else {
      model.selectAllWords { [weak self] in
        self?.desk?.accessibility.say(Words.current.selecting.allWords)
      }
    }
  }
  @objc func find(_ sender: Any?) {
    if model?.find.isOpen == true { goToFindField() } else { model?.openFind() }
  }
  @objc func findNext(_ sender: Any?) { model?.findStep(.next) }
  @objc func findPrevious(_ sender: Any?) { model?.findStep(.previous) }

  // MARK: View

  @objc func switchPages(_ sender: Any?) { model?.switchPages() }
  @objc func switchMargin(_ sender: Any?) { model?.switchMargin() }
  @objc func switchYours(_ sender: Any?) { model?.switchYours() }
  @objc func actualSize(_ sender: Any?) { desk?.show(.size(1)) }
  @objc func zoomIn(_ sender: Any?) { desk?.show(.larger) }
  @objc func zoomOut(_ sender: Any?) { desk?.show(.smaller) }
  @objc func fitWidth(_ sender: Any?) { desk?.show(.width) }
  @objc func fitPage(_ sender: Any?) { desk?.show(.page) }

  // MARK: Tools

  @objc func chooseTool(_ sender: NSMenuItem) {
    // One that is carried already would be put away again.
    if let tool = Self.tool(sender), .tool(tool) != model?.litPlace || tool == .select { model?.pickUp(tool) }
  }
  @objc func chooseShape(_ sender: NSMenuItem) { Self.shape(sender).map { model?.choose($0) } }
  @objc func chooseStamp(_ sender: NSMenuItem) { Self.stamp(sender).map { model?.takeStamp($0) } }

  @objc func chooseSignature(_ sender: Any?) { model?.askForSignature() }

  @objc func highlightWords(_ sender: Any?) { model?.highlightSelectedWords() }

  @objc func nextBlank(_ sender: Any?) { model?.goOn() }
  @objc func previousBlank(_ sender: Any?) { model?.goBack() }
  @objc func useSuggestion(_ sender: Any?) {
    guard let model, let place = activeSuggestion else { return }
    // In a large blank Return begins a line, so with Command it goes on, and what was typed stays.
    if model.goingThrough != nil, model.blank(at: place)?.kind == .block, !model.typedText.isEmpty {
      return model.goOnThrough()
    }
    model.useSuggestion(at: place)
  }

  // MARK: Pages

  @objc func turnRight(_ sender: Any?) { model.map { $0.turnPages($0.chosenPages) } }
  @objc func turnLeft(_ sender: Any?) {
    model.map { $0.turnPages($0.chosenPages, by: QuarterTurn(3)) }
  }
  @objc func straighten(_ sender: Any?) { model.map { $0.straighten($0.chosenPages) } }
  @objc func useOriginal(_ sender: Any?) { model.map { $0.useOriginals($0.chosenPages) } }
  @objc func movePagesUp(_ sender: Any?) { model?.moveChosenPages(by: -1) }
  @objc func movePagesDown(_ sender: Any?) { model?.moveChosenPages(by: 1) }
  @objc func deletePages(_ sender: Any?) { model.map { $0.delete(pages: $0.chosenPages) } }
  /// Beside the words that are selected, or else beside the middle of what can be seen.
  @objc func addRemark(_ sender: Any?) {
    guard let model, let desk else { return }
    model.leaveGrid()
    if model.hasSelectedWords { return model.remarkOnSelectedWords() }
    let y = desk.place.scroll + desk.viewport.height / 3
    if let (page, height) = desk.place(besideMargin: y) { model.beginRemark(beside: height, on: page) }
  }
  @objc func toggleBold(_ sender: Any?) { changeText { $0.isBold.toggle() } }
  @objc func toggleItalic(_ sender: Any?) { changeText { $0.isItalic.toggle() } }
  private func changeText(_ change: (inout TextOptions) -> Void) {
    guard let model, model.writesLetters else { return }
    var options = model.options
    change(&options.text)
    model.setOptions(options)
  }
  @objc func cropPage(_ sender: Any?) {
    guard let model else { return }
    // Among all pages it is about the one that the keys are at, like everything else there.
    if model.gridIsOpen, let page = model.chosenPages.first { model.crop(page) } else { model.beginCropping() }
  }
  @objc func showWholePage(_ sender: Any?) { model.map { $0.showWhole($0.chosenPages) } }
  @objc func toggleLens(_ sender: Any?) { desk?.toggleLens() }
  @objc func editWords(_ sender: Any?) { model?.rewriteSelectedWords() }
  @objc func addPageNumbers(_ sender: Any?) { model?.beginLabels(.numbers) }
  @objc func addWatermark(_ sender: Any?) { model?.beginLabels(.watermark) }
  @objc func pickPages(_ sender: Any?) { model?.press(.pickPages) }
  @objc func toggleGrid(_ sender: Any?) { model?.toggleGrid() }
  @objc func toggleDarkPaper(_ sender: Any?) {
    DarkPaper.isOn.toggle()
    // All windows show the same paper.
    for window in NSApplication.shared.windows {
      (window.windowController as? DocumentWindowController)?.desk?.showPaper()
    }
    desk?.showPaper()
  }
  @objc func showOnePage(_ sender: Any?) { show(.single) }
  @objc func showPageByPage(_ sender: Any?) { show(.one) }
  @objc func showTwoPages(_ sender: Any?) { show(.double) }
  func show(_ view: PagesView) {
    switch view {
    case .one:
      model?.leaveGrid()
      desk?.show(paged: true)
    case .single, .double:
      model?.leaveGrid()
      desk?.show(columns: view == .double ? 2 : 1)
    case .all: toggleGrid(nil)
    case .dark: toggleDarkPaper(nil)
    }
  }
  @objc func toggleBookmark(_ sender: Any?) { model?.toggleBookmark() }
  @objc func showContents(_ sender: Any?) { model.map { $0.openIndex($0.indexTab == .contents ? nil : .contents) } }
  @objc func showMarks(_ sender: Any?) { model.map { $0.openIndex($0.indexTab == .marks ? nil : .marks) } }
  @objc func addBlankPage(_ sender: Any?) { model?.insertBlankPage() }
  @objc func holdBackPages(_ sender: Any?) { if let model { model.holdBack(model.chosenPages) } }
  @objc func putBackLast(_ sender: Any?) { model?.putBackLast() }
  @objc func savePages(_ sender: Any?) { model.map { $0.send(aim: .save, only: $0.chosenPages) } }
  @objc func nextPage(_ sender: Any?) { model?.goToPage(after: 1) }
  @objc func previousPage(_ sender: Any?) { model?.goToPage(after: -1) }
  @objc func askForPage(_ sender: Any?) { model?.askForPage() }
  @objc func revertToOriginal(_ sender: Any?) { model?.askToRevert() }
  /// Moves the keyboard to the pages at the left, from wherever it is.
  @objc func choosePages(_ sender: Any?) {
    model?.endTyping()
    stage?.goToStrip()
  }
}

extension DocumentModel {
  func askToForget() {
    sheet = .forget
    otherWork = 0
    guard let document = saver.document else { return }
    Task {
      let family = try? await engines.keeper.work.family(of: document)
      otherWork = max((family?.count ?? 1) - 1, 0)
    }
  }

  func askForPage() { sheet = .goToPage }

  /// - Parameter number: Counted from 1, as people do.
  func goToPage(number: Int) {
    closeSheet()
    guard packet.pages.indices.contains(number - 1) else { return }
    // Letters that go on somewhere out of sight would bring the paper back.
    endTyping()
    leaveGrid()
    go(to: packet.pages[number - 1].id)
  }

  func moveChosenPages(by step: Int) {
    let chosen = chosenPages
    guard let first = chosen.first, let index = packet.index(of: first) else { return }
    let before = packet.pages[..<index].count { !chosen.contains($0.id) }
    let gap = min(max(before + step, 0), packet.pages.count - chosen.count)
    movePages(chosen, to: gap)
  }

  func putBackLast() { if let lastHeldBack { putBack(lastHeldBack) } }

  func useOriginals(_ pages: [Page.ID]) {
    change(moves: true) { packet in
      for page in pages { try packet.restoreOriginal(of: page) }
    }
  }
}
