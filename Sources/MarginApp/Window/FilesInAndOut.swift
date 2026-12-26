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
    // The name that is proposed goes by everything that is black.
    model.finishLargeStep()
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
    panel.nameFieldStringValue = model.cleaned(model.name).text + " parts"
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
    onJoin(files, self)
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

  private func place(in panel: NSSavePanel) -> URL? { onPanel == nil ? panel.url : chosenPlace }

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
    let name = model.outgoingName(of: copy)
    do {
      let file = try model.outbox.file(for: copy, named: name)
      let picker = SharePicker(file) { [weak self, weak model] outcome in
        switch outcome {
        case .handedOver(let service): model?.wasSent(id, of: pages, named: name, to: service)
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

  /// *Save…* in the last look, while there is no folder for finished PDFs. Once it is asked whether there should be one.
  func save() {
    guard let model, model.copyToSend != nil, !model.isSaving, !hasPanel else { return }
    if Settled.finished.place == .notAsked { model.asksForFolder = true } else { chooseWhereToSave() }
  }

  /// The answer to that: the person chooses each time, and isn't asked again. Whoever was only asked about the folder
  /// hasn't asked to save yet.
  func saveEachTime() {
    let saves = model?.asksOnlyForFolder == false
    Settled.finished.chooseEachTime()
    model?.asksForFolder = false
    if saves { chooseWhereToSave() }
  }

  /// The other answer. The folder is made by the person in the Mac's own window, which is what gives the app permission
  /// for it, and the copy goes into it at once.
  func saveInNewFolder() {
    guard let model, !hasPanel else { return }
    let saves = !model.asksOnlyForFolder
    model.asksForFolder = false
    let copy = model.copyToSend?.id
    Task {
      let panel = await FolderPanel.make()
      // It has gone with whatever it was asked for, if somebody was quicker.
      guard copy == model.copyToSend?.id, !model.isClosed else { return }
      ask(panel) { [weak self] in
        guard let self, let folder = place(in: panel) else { return }
        if saves { return model.save(inNew: folder) }
        Task {
          do { try await Settled.finished.use(folder) } catch {
            model.couldNotSave(error, Words.current.finished.notMade)
          }
        }
      }
    }
  }

  /// The quiet line under the buttons of the last look, while the person is asked where each copy goes: the question
  /// about one folder once more. Nothing is saved before somebody presses a button for it.
  func askForFolderAgain() {
    guard let model, model.copyToSend != nil, !model.isSaving, !hasPanel else { return }
    model.asksForFolder = true
    model.asksOnlyForFolder = true
  }

  /// The last of the Mac's windows may still be on its way out, and no other can open before it has gone.
  func chooseWhereToSaveSoon() {
    Task {
      for _ in 0..<100 where hasPanel { try? await Task.sleep(for: .milliseconds(20)) }
      chooseWhereToSave()
    }
  }

  func chooseWhereToSave() {
    guard let model, let copy = model.copyToSend, !model.isSaving, !hasPanel else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    let name = model.outgoingName(of: copy)
    // Only beside the original the two could be taken for each other. Whoever typed a name has said what it is to be.
    let isUsual = name.text == model.name && model.naming?.isTyped != true
    panel.nameFieldStringValue = Outbox.fileName(for: name.text + (isUsual ? " copy" : ""))
    let choices = SaveChoices(copy, in: panel)
    saveChoices = choices
    ask(panel) { [weak self] in
      guard let url = self?.place(in: panel) else { return }
      // The window has asked for the same before. Should it ever let it through, no file is made.
      if choices.passwordsDiffer { return model.couldNotSave(PasswordsDiffer()) }
      model.save(to: url, as: choices.choice)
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
        if let model { model.show(notice) } else { state.messages.say(notice) }
      }
    }
  }
}
