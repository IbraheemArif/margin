import AppKit
import MarginCore
import UniformTypeIdentifiers

/// The one window: its layout, and what its buttons and menu items do to the packet.
final class EditorWindow: NSWindowController {
  private var packet: Packet?
  private var selected = 0
  private let canvas = PageCanvas()
  private let strip = PageStrip()
  private let toolButtons = NSStackView()
  private let fileTitle = makeLabel("", 18, .semibold)
  private let pageCount = makeLabel("", 11, .medium, .muted)
  private let status = makeLabel("", 12, .medium, .accent)
  private let toolTitle = makeLabel("", 16, .semibold)
  private let toolHint = NSTextField(wrappingLabelWithString: "")

  private var page: Page? {
    guard let packet, packet.pages.indices.contains(selected) else { return nil }
    return packet.pages[selected]
  }

  init() {
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 1230, height: 810),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = productName + "  —  Document workspace"
    window.minSize = CGSize(width: 940, height: 640)
    // Otherwise macOS may keep a picture of the open document for the next launch.
    window.isRestorable = false
    super.init(window: window)
    canvas.delegate = self
    strip.onChoose = { [weak self] index in
      self?.selected = index
      self?.refresh()
    }
    layOut()
    choose(.navigate)
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("The window is built in code.") }

  // MARK: Files

  var isEmpty: Bool { packet == nil }

  func open(_ url: URL) {
    attempt {
      packet = Packet(try SourceFile(opening: url))
      fileTitle.stringValue = url.deletingPathExtension().lastPathComponent
      selected = 0
    }
  }

  @objc func openFile() {
    if let url = chooseFile() { open(url) }
  }

  @objc func appendFile() {
    guard let url = chooseFile() else { return }
    attempt { try packet?.append(SourceFile(opening: url)) }
  }

  @objc func exportAll() {
    export(packet?.pages ?? [], named: "Edited packet.pdf")
  }

  @objc func extractPage() {
    export(page.map { [$0] } ?? [], named: "Extracted page.pdf")
  }

  private func export(_ pages: [Page], named name: String) {
    guard let packet, let window else { return }
    let asPictures = Export.isPicturesOnly(pages)
    if asPictures {
      let alert = NSAlert()
      alert.messageText = "Export an image-only field copy?"
      alert.informativeText =
        "This makes a new PDF from page pixels at 144 dpi and permanently applies the marked regions. Searchable text, links, forms, and file attachments are omitted. The files you opened are not changed."
      alert.addButton(withTitle: "Export copy")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else { return }
    }
    do {
      // Made before asking where to save it, so a page that can't be handled stops everything
      // while there is still no file.
      let copy = try Export.data(for: pages)
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.pdf]
      panel.nameFieldStringValue = asPictures ? "Clean field copy.pdf" : name
      if !asPictures {
        panel.message =
          "Only these pages are copied. Bookmarks, links, comments, attached files and document details are left out, and filled-in forms become part of the page. Anything hidden on these pages stays: covered or cropped text, and details inside photos, such as where they were taken. A shared font can still show which letters were used on pages you left out."
      }
      guard panel.runModal() == .OK, let destination = panel.url else { return }
      try packet.save(copy, to: destination)
      status.stringValue = "Saved " + destination.lastPathComponent
    } catch {
      NSAlert(error: error).beginSheetModal(for: window)
    }
  }

  private func chooseFile() -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    return panel.runModal() == .OK ? panel.url : nil
  }

  // MARK: Editing

  @objc func undo() {
    attempt {
      let changed = packet?.undo()?.page
      if let changed, let index = packet?.index(of: changed) { selected = index }
    }
  }

  @objc func removePage() {
    attempt {
      if let page { try packet?.takeOut(page.id) }
    }
  }

  @objc func moveEarlier() { move(to: selected - 1) }
  @objc func moveLater() { move(to: selected + 1) }

  private func move(to index: Int) {
    guard let page, packet?.pages.indices.contains(index) == true else { return }
    packet?.move(page.id, to: index)
    selected = index
    refresh()
  }

  @objc private func chooseTool(_ button: NSButton) { choose(Tool.allCases[button.tag]) }

  private func choose(_ tool: Tool) {
    canvas.tool = tool
    toolTitle.stringValue = tool.rawValue
    toolHint.stringValue = tool.hint
    for case let button as NSButton in toolButtons.arrangedSubviews {
      let isOn = Tool.allCases[button.tag] == tool
      button.layer?.backgroundColor = (isOn ? NSColor(hex: 0xDBEAE0) : .clear).cgColor
      button.contentTintColor = isOn ? .accent : .ink
      button.font = .systemFont(ofSize: 13, weight: isOn ? .semibold : .regular)
      button.setAccessibilityValue(isOn ? "Selected" : "")
    }
  }

  /// Runs a change, says so if it fails, and shows the result either way.
  private func attempt(_ change: () throws -> Void) {
    do { try change() } catch { NSAlert(error: error).runModal() }
    refresh()
  }

  private func refresh() {
    let pages = packet?.pages ?? []
    selected = min(max(selected, 0), max(pages.count - 1, 0))
    strip.show(pages, selected: selected)
    canvas.page = page
    pageCount.stringValue = pages.isEmpty ? "" : "Page \(selected + 1) of \(pages.count)"
    let marked = pages.reduce(0) { $0 + $1.blackoutCount }
    status.stringValue =
      marked == 0
      ? "Working locally"
      : "\(marked) marked region\(marked == 1 ? "" : "s")  ·  Clean export required"
  }
}

extension EditorWindow: PageCanvasDelegate {
  func canvas(_ canvas: PageCanvas, didDraw points: [CGPoint]) {
    guard let page, let mark = canvas.tool.mark(from: points) else { return }
    attempt { try packet?.add(mark, to: page.id) }
  }

  func canvas(_ canvas: PageCanvas, didClickAt point: CGPoint) {
    guard let page else { return }
    let alert = NSAlert()
    alert.messageText = "Add a text note"
    let field = NSTextField(string: "")
    field.frame = CGRect(x: 0, y: 0, width: 280, height: 26)
    alert.accessoryView = field
    alert.addButton(withTitle: "Add")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
    attempt { try packet?.add(.text(field.stringValue, at: point, on: page), to: page.id) }
  }
}

// MARK: - Layout

extension EditorWindow {
  private func layOut() {
    guard let window else { return }
    let root = makeSurface(.white)
    window.contentView = root
    let bar = makeSurface(.white)
    let foot = makeSurface(.chrome)
    let left = makeSurface(.chrome)
    let right = makeSurface(NSColor(hex: 0xFBFCF9))
    for view in [bar, foot, left, right, canvas] {
      root.addSubview(view)
      view.translatesAutoresizingMaskIntoConstraints = false
    }
    NSLayoutConstraint.activate([
      bar.topAnchor.constraint(equalTo: root.topAnchor),
      bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      bar.heightAnchor.constraint(equalToConstant: 66),
      foot.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      foot.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      foot.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      foot.heightAnchor.constraint(equalToConstant: 32),
      left.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      left.widthAnchor.constraint(equalToConstant: 175),
      left.topAnchor.constraint(equalTo: bar.bottomAnchor),
      left.bottomAnchor.constraint(equalTo: foot.topAnchor),
      right.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      right.widthAnchor.constraint(equalToConstant: 207),
      right.topAnchor.constraint(equalTo: bar.bottomAnchor),
      right.bottomAnchor.constraint(equalTo: foot.topAnchor),
      canvas.leadingAnchor.constraint(equalTo: left.trailingAnchor),
      canvas.trailingAnchor.constraint(equalTo: right.leadingAnchor),
      canvas.topAnchor.constraint(equalTo: bar.bottomAnchor),
      canvas.bottomAnchor.constraint(equalTo: foot.topAnchor),
    ])
    pin(header(), to: bar, inset: 14)
    pin(makeStack(.horizontal, [pageCount, makeSpacer(), status], spacing: 7), to: foot, inset: 6)
    pin(pagesColumn(), to: left, inset: 13)
    pin(toolsColumn(), to: right, inset: 16)
  }

  private func header() -> NSView {
    let wordmark = NSImageView()
    wordmark.image = Bundle.main.url(forResource: "Wordmark", withExtension: "png")
      .flatMap(NSImage.init(contentsOf:))
    wordmark.imageScaling = .scaleProportionallyUpOrDown
    wordmark.setAccessibilityLabel(productName)
    wordmark.widthAnchor.constraint(equalToConstant: 89).isActive = true
    wordmark.heightAnchor.constraint(equalToConstant: 30).isActive = true
    let export = makeButton("Export PDF", "square.and.arrow.up", self, #selector(exportAll))
    export.bezelColor = .accent
    return makeStack(
      .horizontal,
      [
        wordmark, makeLabel("/", 20, .light, .muted), fileTitle, makeSpacer(),
        makeButton("Open", "folder", self, #selector(openFile)),
        makeButton("Append", "doc.on.doc", self, #selector(appendFile)),
        export,
      ], spacing: 12)
  }

  private func pagesColumn() -> NSView {
    let order = makeStack(
      .horizontal,
      [
        makeButton("Earlier", nil, self, #selector(moveEarlier)),
        makeButton("Later", nil, self, #selector(moveLater)),
      ], spacing: 3)
    let column = makeStack(
      .vertical,
      [
        makeLabel("Pages", 14, .semibold), strip, order,
        makeButton("Extract page", "rectangle.on.rectangle", self, #selector(extractPage)),
        makeButton("Remove page", "minus.rectangle", self, #selector(removePage)),
      ], spacing: 8)
    column.alignment = .centerX
    strip.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    strip.setContentHuggingPriority(.init(1), for: .vertical)
    return column
  }

  private func toolsColumn() -> NSView {
    toolButtons.orientation = .vertical
    toolButtons.alignment = .leading
    toolButtons.spacing = 3
    for (index, tool) in Tool.allCases.enumerated() {
      let button = makeButton(tool.rawValue, tool.symbol, self, #selector(chooseTool(_:)))
      button.tag = index
      button.bezelStyle = .inline
      button.isBordered = false
      button.alignment = .left
      button.imageHugsTitle = false
      button.wantsLayer = true
      button.layer?.cornerRadius = 5
      button.widthAnchor.constraint(equalToConstant: 169).isActive = true
      button.heightAnchor.constraint(equalToConstant: 29).isActive = true
      toolButtons.addArrangedSubview(button)
    }
    toolHint.font = .systemFont(ofSize: 12)
    toolHint.textColor = .muted
    toolHint.widthAnchor.constraint(equalToConstant: 168).isActive = true
    let line = NSBox()
    line.boxType = .separator
    line.widthAnchor.constraint(equalToConstant: 164).isActive = true
    return makeStack(
      .vertical,
      [
        makeLabel("Markup", 18, .semibold), toolButtons, line, toolTitle, toolHint,
        makeButton("Undo last change", "arrow.uturn.backward", self, #selector(undo)),
        makeSpacer(),
      ], spacing: 13)
  }
}
