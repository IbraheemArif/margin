import AppKit
import MarginUI

/// The Mac's own windows for saying where finished PDFs go. Only what is chosen in one of them may the app write into.
@MainActor
enum FolderPanel {
  /// For the first time: makes a folder with the usual name in Documents, or confirms the one that is there.
  static func make() async -> NSSavePanel {
    let suggestion = FinishedPDFs.suggestion
    let isThere = await finished(within: .milliseconds(500)) {
      try? await DiskThreads.run {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: suggestion.path, isDirectory: &isFolder) && isFolder.boolValue
      }
    }
    // In the sandbox it may not be seen, and in the cloud it can take its time. Then the window for saving opens, and
    // whoever keeps the name there chooses the folder that is there, see `FinishedPDFs.use`.
    if isThere == true {
      return choose(from: suggestion, saying: Words.current.finished.confirmMessage)
    }
    let words = Words.current.finished
    let panel = NSSavePanel()
    remember(panel, at: FinishedPDFs.documents)
    panel.allowedContentTypes = []
    panel.nameFieldLabel = words.folderLabel
    panel.nameFieldStringValue = words.folder
    panel.message = words.createMessage
    panel.prompt = words.create
    panel.showsTagField = false
    return panel
  }

  /// For another one that is there already, or is made in this window.
  static func choose(from folder: URL, saying message: String = Words.current.finished.chooseMessage) -> NSOpenPanel {
    let panel = NSOpenPanel()
    remember(panel, at: folder)
    (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
    panel.message = message
    panel.prompt = Words.current.finished.confirm
    return panel
  }

  /// With a name of its own the window doesn't change where those for other files open.
  private static func remember(_ panel: NSSavePanel, at folder: URL) {
    panel.identifier = NSUserInterfaceItemIdentifier("FinishedPDFs")
    panel.directoryURL = folder
  }
}
