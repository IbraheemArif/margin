import AppKit
import MarginUI
import SwiftUI
import UniformTypeIdentifiers

/// What the window for saving offers under the name of the file.
@MainActor
@Observable
final class SaveChoices {
  var choice = SaveChoice() { didSet { if choice.format != oldValue.format { follow() } } }
  /// How large the file will be, in bytes. Zero if it can't be made smaller like this, and nothing while that is tried.
  private(set) var sizes: [SaveChoice.Size: Int] = [:]
  let pages: Int
  @ObservationIgnored private weak var panel: NSSavePanel?
  @ObservationIgnored private var trying: Task<Void, Never>?

  init(_ copy: CheckedCopy, in panel: NSSavePanel) {
    pages = copy.report.pages
    sizes[.whole] = copy.data.count
    self.panel = panel
    trying = Task { [weak self] in
      for size in [SaveChoice.Size.smaller, .smallest] {
        let made = try? await aside(at: .utility) { copy.made(size)?.count ?? 0 }
        guard !Task.isCancelled else { return }
        self?.sizes[size] = made ?? 0
      }
    }
    let host = NSHostingView(rootView: SaveOptionsView(choices: self))
    host.frame.size = host.fittingSize
    panel.accessoryView = host
    follow()
  }

  /// The window has closed. Whatever is still written has its own copy of the password.
  func end() {
    trying?.cancel()
    choice.password = ""
  }

  /// Several pictures go into a folder, which has no ending.
  private func follow() {
    guard let panel else { return }
    let isFolder = choice.format != .pdf && pages > 1
    let name = (panel.nameFieldStringValue as NSString).deletingPathExtension
    panel.allowedContentTypes = isFolder ? [] : [choice.format.type]
    panel.nameFieldStringValue =
      isFolder ? name : name + "." + (choice.format.type.preferredFilenameExtension ?? choice.format.rawValue)
  }
}

/// Plain Mac controls, because they stand in a window of the Mac's own.
struct SaveOptionsView: View {
  @Bindable var choices: SaveChoices

  var body: some View {
    let words = Words.current.saving
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) {
      GridRow {
        Text(words.format).gridColumnAlignment(.trailing)
        Picker(words.format, selection: $choices.choice.format) {
          ForEach(SaveChoice.Format.allCases, id: \.self) { Text(words.formats($0.rawValue)).tag($0) }
        }
        .frame(width: 250, alignment: .leading)
      }
      if choices.choice.format == .pdf {
        GridRow {
          Text(words.size)
          Picker(words.size, selection: $choices.choice.size) {
            ForEach(SaveChoice.Size.allCases, id: \.self) { size in
              Text(name(of: size)).tag(size).disabled(choices.sizes[size] == 0)
            }
          }
          .frame(width: 250, alignment: .leading)
        }
        GridRow {
          Text(words.password)
          SecureField(words.noPassword, text: $choices.choice.password).frame(width: 242)
        }
        if !choices.choice.password.isEmpty {
          GridRow {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            Text(words.passwordHint).font(.callout).foregroundStyle(.secondary).frame(width: 250, alignment: .leading)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      } else {
        GridRow {
          Text(words.sharpness)
          Picker(words.sharpness, selection: $choices.choice.sharpness) {
            Text(words.forScreen).tag(CGFloat(120))
            Text(words.usual).tag(CGFloat(200))
            Text(words.forPrint).tag(CGFloat(300))
          }
          .frame(width: 250, alignment: .leading)
        }
        if choices.pages > 1 {
          GridRow {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            Text(words.inFolder(choices.pages)).font(.callout).foregroundStyle(.secondary)
          }
        }
      }
    }
    .labelsHidden()
    .padding(EdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20))
    .frame(width: 400, height: 164, alignment: .top)
  }

  private func name(of size: SaveChoice.Size) -> String {
    let words = Words.current.saving
    let name = words.sizes(size.rawValue)
    guard let bytes = choices.sizes[size] else { return name }
    guard bytes > 0 else { return words.notSmaller(name) }
    return name + "  ·  " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
}
