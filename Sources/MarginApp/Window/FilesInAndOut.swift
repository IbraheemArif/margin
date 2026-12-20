import AppKit
import MarginCore
import MarginUI
import PrivateStore
import UniformTypeIdentifiers

// Choosing files, and letting a finished copy go.

extension DocumentWindowController {
  // MARK: Choosing files

  public func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.allowsMultipleSelection = true
    ask(panel) { [weak self] in
      if let self { self.onOpen(panel.urls, self) }
    }
  }

  /// The version from before, which is only read.
  func chooseFileToCompare() {
    guard let model else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    panel.message = Words.current.comparing.choose
    panel.prompt = Words.current.comparing.button
    ask(panel) { if let file = panel.url { model.compare(with: file) } }
  }

  /// One document becomes several files, in a folder.
  func chooseHowToSplit() {
    guard let model, model.packet.pages.count > 1 else { return }
    let words = Words.current.splitting
    let ways = model.splitWays
    let list = NSPopUpButton(frame: CGRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
    for way in ways {
      let count = model.parts(by: way).count
      switch way {
      case .chapters: list.addItem(withTitle: words.byChapter(count))
      case .every(let size): list.addItem(withTitle: words.every(size, count))
      }
    }
    let panel = NSSavePanel()
    panel.allowedContentTypes = []
    panel.nameFieldStringValue = model.name + " parts"
    panel.prompt = words.button
    let box = NSView(frame: CGRect(x: 0, y: 0, width: 340, height: 54))
    list.setFrameOrigin(CGPoint(x: 20, y: 14))
    box.addSubview(list)
    panel.accessoryView = box
    ask(panel) {
      guard let folder = panel.url, ways.indices.contains(list.indexOfSelectedItem) else { return }
      model.split(ways[list.indexOfSelectedItem], to: folder)
    }
  }

  /// Several files become one document: the one that is open, or a new one.
  func chooseFilesToJoin() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.allowsMultipleSelection = true
    panel.prompt = Words.current.menus.joinButton
    ask(panel) { [weak self] in self?.join(panel.urls) }
  }

  /// In the order of their names, with 2 before 10. The pages can be put in another order afterwards.
  func join(_ files: [URL]) {
    let files = files.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }
    if let model {
      model.insert(files, at: model.packet.pages.count, goesThere: true)
      return
    }
    guard let first = files.first else { return }
    onOpen([first], self)
    let others = Array(files.dropFirst())
    guard !others.isEmpty else { return }
    Task { [weak self] in
      // A file with a password waits for somebody, and a large one takes a moment.
      for _ in 0..<600 {
        // Somebody may have thought better of the first one, and opened something else since.
        guard let self, self.file == first else { return }
        if let model = self.model { return _ = model.insert(others, at: model.packet.pages.count) }
        try? await Task.sleep(for: .milliseconds(200))
      }
    }
  }

  /// Whether a panel of the Mac hangs on the window. While one does, nothing asks for another: macOS
  /// would keep it, and show it once the first one is answered.
  var hasPanel: Bool { panel != nil || printing != nil || window?.attachedSheet != nil }

  /// - Parameter done: Whatever the answer was, after it was used.
  private func ask(_ new: NSSavePanel, then use: @escaping () -> Void, done: @escaping () -> Void = {}) {
    guard let window, !hasPanel else { return }
    panel = new
    onAnswer = { [weak self] answer in
      self?.panel = nil
      self?.onAnswer = nil
      if answer == .OK { use() }
      done()
    }
    if let onPanel { return onPanel(new) }
    new.beginSheetModal(for: window) { [weak self] in self?.onAnswer?($0) }
  }

  /// Lets the person show where a document has gone that there is work on.
  func chooseFile(for document: Document) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.message = document.name
    ask(panel) { [weak self] in
      if let self, let url = panel.url { self.onFound(document, url, self) }
    }
  }

  /// Adds files after the page that is open, and goes to the first of them.
  func chooseFilesToInsert() {
    guard let model else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.allowsMultipleSelection = true
    panel.prompt = "Insert"
    ask(panel) {
      let index = model.currentPage.flatMap { model.packet.index(of: $0) }
      model.insert(
        panel.urls, at: index.map { $0 + 1 } ?? model.packet.pages.count, goesThere: true)
    }
  }

  // MARK: Letting a copy go

  /// Shows the Mac's own list at the button that was pressed: Mail, Messages, AirDrop and whatever else
  /// is there.
  func shareCopy(at button: NSView?) {
    guard let model, let copy = model.copyToSend, let button = button ?? sheets else { return }
    let (id, pages) = (copy.id, copy.pages)
    do {
      let file = try model.outbox.file(for: copy, named: model.outgoingName)
      let picker = SharePicker(file) { [weak self, weak model] outcome in
        switch outcome {
        case .handedOver: model?.wasSent(id, of: pages)
        case .failed(let error): model?.couldNotSend(id, error)
        case .givenUp: break
        }
        // Mail reads the file a moment after it was handed over.
        let isTaken = if case .handedOver = outcome { true } else { false }
        model?.outbox.delete(file, after: isTaken ? Outbox.patience : .seconds(1))
        self?.sharing.removeAll { $0.file == file }
      }
      sharing.append(picker)
      if let onShare { onShare(picker, button) } else { picker.show(at: button) }
    } catch { model.couldNotSend(id, error) }
  }

  func chooseWhereToSave() {
    guard let model, let copy = model.copyToSend, !hasPanel else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    let name = model.sendingOnly == nil ? model.name + " copy" : model.outgoingName
    panel.nameFieldStringValue = Outbox.fileName(for: name)
    let choices = SaveChoices(copy, in: panel)
    saveChoices = choices
    ask(panel) {
      if let url = panel.url { model.save(to: url, as: choices.choice) }
    } done: { [weak self] in
      // The Mac may hold on to its panel, and with it to the password.
      choices.end()
      self?.saveChoices = nil
    }
  }

  // MARK: Forgetting

  /// The person read what goes, and agreed.
  func forget() {
    guard let gone = state.forgetting.flatMap({ DocumentID($0.id) }) ?? model?.saver.document else {
      return
    }
    model?.closeSheet()
    state.forgetting = nil
    forget(gone)
  }

  private func forget(_ document: DocumentID) {
    Task {
      do { try await onForget(document) } catch {
        let notice = Notice.notForgotten(error) { [weak self] in self?.forget(document) }
        if let model { model.show(notice) } else { state.say(notice) }
      }
    }
  }
}
