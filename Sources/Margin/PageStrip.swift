import AppKit
import MarginCore

/// The column of small pages beside the canvas.
final class PageStrip: NSScrollView {
  private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
  }

  var onChoose: ((Int) -> Void)?
  private let entries = NSStackView()
  private var pictures: [Page.ID: (marks: [Mark], image: NSImage)] = [:]

  init() {
    super.init(frame: .zero)
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true
    entries.orientation = .vertical
    entries.alignment = .centerX
    entries.spacing = 12
    let host = TopDownView()
    documentView = host
    host.addSubview(entries)
    host.translatesAutoresizingMaskIntoConstraints = false
    entries.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(equalTo: contentView.widthAnchor),
      entries.topAnchor.constraint(equalTo: host.topAnchor, constant: 6),
      entries.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -10),
      entries.centerXAnchor.constraint(equalTo: host.centerXAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("The window is built in code.") }

  func show(_ pages: [Page], selected: Int) {
    entries.arrangedSubviews.forEach { $0.removeFromSuperview() }
    var kept: [Page.ID: (marks: [Mark], image: NSImage)] = [:]
    for (index, page) in pages.enumerated() {
      let image: NSImage
      if let known = pictures[page.id], known.marks == page.marks {
        image = known.image
      } else {
        image = picture(of: page)
      }
      kept[page.id] = (page.marks, image)
      entries.addArrangedSubview(entry(image, index: index, isSelected: index == selected))
    }
    pictures = kept
  }

  private func entry(_ image: NSImage, index: Int, isSelected: Bool) -> NSView {
    let button = NSButton(image: image, target: self, action: #selector(choose(_:)))
    button.tag = index
    button.isBordered = false
    button.imageScaling = .scaleProportionallyUpOrDown
    button.wantsLayer = true
    button.layer?.borderWidth = isSelected ? 2 : 0.7
    button.layer?.borderColor = (isSelected ? NSColor.accent : .lightGray).cgColor
    button.widthAnchor.constraint(equalToConstant: 96).isActive = true
    button.heightAnchor.constraint(equalToConstant: 117).isActive = true
    button.setAccessibilityLabel("Page \(index + 1)")
    let label = makeLabel(
      "Page \(index + 1)", 11, isSelected ? .semibold : .regular, isSelected ? .accent : .muted)
    let entry = makeStack(.vertical, [button, label], spacing: 4)
    entry.alignment = .centerX
    return entry
  }

  private func picture(of page: Page) -> NSImage {
    let scale = min(91 / page.size.width, 113 / page.size.height)
    let size = CGSize(width: page.size.width * scale, height: page.size.height * scale)
    let image = NSImage(size: size)
    // Drawn now and kept: an image that draws itself on demand would redo every page each time.
    for pixels in [1.0, 2.0] {
      guard
        let context = CGContext(
          data: nil, width: Int(ceil(size.width * pixels)), height: Int(ceil(size.height * pixels)),
          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { continue }
      context.setFillColor(.white)
      context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
      context.scaleBy(x: scale * pixels, y: scale * pixels)
      page.draw(in: context)
      guard let drawn = context.makeImage() else { continue }
      let picture = NSBitmapImageRep(cgImage: drawn)
      picture.size = size
      image.addRepresentation(picture)
    }
    return image
  }

  @objc private func choose(_ button: NSButton) { onChoose?(button.tag) }
}
