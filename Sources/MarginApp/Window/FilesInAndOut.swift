import AppKit
import MarginCore
import MarginUI
import UniformTypeIdentifiers

// Choosing files, and letting a finished copy go.

extension DocumentWindowController {
  // MARK: Choosing files

  public func chooseFile() {
    guard let window else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.allowsMultipleSelection = true
    panel.beginSheetModal(for: window) { [weak self] answer in
      guard let self, answer == .OK else { return }
      self.onOpen(panel.urls, self)
    }
  }

  /// Adds files after the page that is open.
  func chooseFilesToInsert() {
    guard let window, let model else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf, .image]
    panel.allowsMultipleSelection = true
    panel.prompt = "Insert"
    panel.beginSheetModal(for: window) { answer in
      guard answer == .OK else { return }
      let index = model.currentPage.flatMap { model.packet.index(of: $0) }
      model.insert(panel.urls, at: index.map { $0 + 1 } ?? model.packet.pages.count)
    }
  }

  // MARK: Letting a copy go

  /// Shows the Mac's own list: Mail, Messages, AirDrop and whatever else is there.
  func shareCopy() {
    guard let model, let copy = model.copyToSend, let sheets else { return }
    do {
      let file = try model.outbox.file(for: copy, named: model.outgoingName)
      let picker = SharePicker(file) { [weak model] isSent in
        if isSent { model?.wasSent() }
        // Mail reads the file a moment after it was handed over.
        model?.outbox.empty(after: .seconds(isSent ? 120 : 1))
      }
      share = picker
      // Under the button that says Send.
      let button = CGRect(
        x: sheets.bounds.maxX - 12 - LastLook.width + 28, y: 400, width: 220, height: 40)
      picker.show(at: picker.place(of: "Send", in: sheets) ?? button, in: sheets)
    } catch { model.show(error) }
  }

  func chooseWhereToSave() {
    guard let model, model.copyToSend != nil, let window else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    let name = model.sendingOnly == nil ? model.name + " copy" : model.outgoingName
    panel.nameFieldStringValue = Outbox.fileName(for: name)
    panel.beginSheetModal(for: window) { answer in
      guard answer == .OK, let url = panel.url else { return }
      model.save(to: url)
    }
  }

  /// Deletes the work on a document and closes it, because there is nothing left to show of it.
  func forget(_ model: DocumentModel) {
    model.closeSheet()
    Task {
      await model.forget()
      onKept()
      putAway()
    }
  }
}
