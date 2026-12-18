import AppKit

/// The name lives in Resources/Info.plist and nowhere else, because it may still change.
let productName =
  Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
  ?? ProcessInfo.processInfo.processName

extension NSColor {
  convenience init(hex: Int) {
    self.init(
      srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255, alpha: 1)
  }

  static let ink = NSColor(hex: 0x1D3330)
  static let accent = NSColor(hex: 0x29665D)
  static let muted = NSColor(hex: 0x57706A)
  static let chrome = NSColor(hex: 0xF4F5F0)
}

@MainActor
func makeLabel(
  _ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .ink
) -> NSTextField {
  let label = NSTextField(labelWithString: text)
  label.font = .systemFont(ofSize: size, weight: weight)
  label.textColor = color
  label.lineBreakMode = .byTruncatingTail
  return label
}

@MainActor
func makeButton(
  _ title: String, _ symbol: String?, _ target: AnyObject, _ action: Selector
) -> NSButton {
  let button = NSButton(title: title, target: target, action: action)
  button.bezelStyle = .rounded
  button.font = .systemFont(ofSize: 12, weight: .medium)
  if let symbol {
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    button.imagePosition = .imageLeading
  }
  return button
}

@MainActor
func makeStack(
  _ orientation: NSUserInterfaceLayoutOrientation, _ views: [NSView], spacing: CGFloat
) -> NSStackView {
  let stack = NSStackView(views: views)
  stack.orientation = orientation
  stack.alignment = orientation == .horizontal ? .centerY : .leading
  stack.spacing = spacing
  return stack
}

@MainActor
func makeSurface(_ color: NSColor) -> NSView {
  let view = NSView()
  view.wantsLayer = true
  view.layer?.backgroundColor = color.cgColor
  return view
}

@MainActor
func makeSpacer() -> NSView {
  let view = NSView()
  view.setContentHuggingPriority(.init(1), for: .horizontal)
  view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
  return view
}

@MainActor
func pin(_ view: NSView, to host: NSView, inset: CGFloat = 0) {
  host.addSubview(view)
  view.translatesAutoresizingMaskIntoConstraints = false
  NSLayoutConstraint.activate([
    view.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: inset),
    view.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -inset),
    view.topAnchor.constraint(equalTo: host.topAnchor, constant: inset),
    view.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -inset),
  ])
}
