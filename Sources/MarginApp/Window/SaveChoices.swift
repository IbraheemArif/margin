import AppKit
import MarginUI
import SwiftUI
import UniformTypeIdentifiers

/// What the window for saving offers under the name of the file.
@MainActor
@Observable
final class SaveChoices: NSObject, NSOpenSavePanelDelegate {
  var choice = SaveChoice() {
    didSet {
      if choice.format != oldValue.format { follow(after: oldValue.format) }
      if choice.password.isEmpty { again = "" }
    }
  }
  /// The password once more. Nobody sees what they type, and one wrong letter would close the file for good.
  var again = ""
  /// Both were typed, and aren't the same. Only pictures have none.
  var passwordsDiffer: Bool { choice.format == .pdf && choice.password != again }
  /// How large the file will be, in bytes. Zero if it can't be made smaller like this, and nothing while that is tried.
  private(set) var sizes: [SaveChoice.Size: Int] = [:]
  let pages: Int
  @ObservationIgnored private weak var panel: NSSavePanel?
  @ObservationIgnored private var trying: Task<Void, Never>?

  init(_ copy: CheckedCopy, in panel: NSSavePanel) {
    pages = copy.report.pages
    self.panel = panel
    super.init()
    sizes[.whole] = copy.data.count
    panel.delegate = self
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
    (choice.password, again) = ("", "")
  }

  /// *Save* was pressed. With two different passwords the window stays as it is, and says why.
  func panel(_ sender: Any, validate url: URL) throws {
    if passwordsDiffer { throw PasswordsDiffer() }
  }

  /// Several pictures go into a folder, which has no ending.
  private func follow(after old: SaveChoice.Format? = nil) {
    guard let panel else { return }
    let isFolder = choice.isFolder(for: pages)
    var name = panel.nameFieldStringValue
    // Only what stands for the kind of file. A name can have full stops of its own.
    let ending = UTType(filenameExtension: (name as NSString).pathExtension)
    if ending == (old ?? choice.format).type { name = (name as NSString).deletingPathExtension }
    panel.allowedContentTypes = isFolder ? [] : [choice.format.type]
    panel.nameFieldStringValue =
      isFolder ? name : name + "." + (choice.format.type.preferredFilenameExtension ?? choice.format.rawValue)
  }
}

struct PasswordsDiffer: LocalizedError {
  var errorDescription: String? { Words.current.saving.passwordsDiffer }
}

/// Plain Mac controls, because they stand in a window of the Mac's own.
struct SaveOptionsView: View {
  @Bindable var choices: SaveChoices

  /// The labels end and the controls begin where they do in every row, whichever rows there are.
  private static let label: CGFloat = 76
  private static let control: CGFloat = 244

  var body: some View {
    let words = Words.current.saving
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) {
      GridRow {
        Text(words.format).frame(width: Self.label, alignment: .trailing).gridColumnAlignment(.trailing)
        Picker(words.format, selection: $choices.choice.format) {
          ForEach(SaveChoice.Format.allCases, id: \.self) { Text(words.formats($0.rawValue)).tag($0) }
        }
        .modifier(AsWide(width: Self.control))
      }
      if choices.choice.format == .pdf {
        GridRow {
          Text(words.size)
          Picker(words.size, selection: $choices.choice.size) {
            ForEach(SaveChoice.Size.allCases, id: \.self) { size in
              Text(name(of: size)).tag(size).disabled(choices.sizes[size] == 0)
            }
          }
          .modifier(AsWide(width: Self.control))
        }
        GridRow {
          Text(words.password)
          SecureField(words.passwordName, text: $choices.choice.password, prompt: Text(words.noPassword))
            .frame(width: Self.control)
        }
        if !choices.choice.password.isEmpty {
          GridRow {
            Text(words.passwordAgain)
            SecureField(words.passwordAgainName, text: $choices.again, prompt: Text(""))
              .frame(width: Self.control)
          }
          GridRow {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            Text(hint).font(.callout).foregroundStyle(saysTheyDiffer ? .primary : .secondary).frame(
              width: Self.control, alignment: .leading
            )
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
          .modifier(AsWide(width: Self.control))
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
    .frame(width: 400, height: 196, alignment: .top)
  }

  /// That they differ is only said once the second one is as long, and not while it is being typed.
  private var hint: String {
    let words = Words.current.saving
    return saysTheyDiffer ? words.passwordsDiffer : words.passwordHint
  }

  private var saysTheyDiffer: Bool {
    choices.passwordsDiffer && choices.again.count >= choices.choice.password.count
  }

  private func name(of size: SaveChoice.Size) -> String {
    let words = Words.current.saving
    let name = words.sizes(size.rawValue)
    guard let bytes = choices.sizes[size] else { return name }
    guard bytes > 0 else { return words.notSmaller(name) }
    return name + "  ·  " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
}

/// A list is as wide as the fields under it, where the Mac lets it be. Before macOS 26 it is as wide as its words.
private struct AsWide: ViewModifier {
  let width: CGFloat

  func body(content: Content) -> some View {
    if #available(macOS 26, *) {
      content.buttonSizing(.flexible).frame(width: width)
    } else {
      content.frame(width: width, alignment: .leading)
    }
  }
}
