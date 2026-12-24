import AppKit
import PDFKit

/// The screen of a plain Mac: a bar of menus, a desktop with files on it, a row of apps, and the windows over them.
/// Places are in points from the top left.
@MainActor
final class Screen {
  static let bar: CGFloat = 25
  static let dock: CGFloat = 72
  let size: CGSize
  private let mac: OwnMac
  private var little: [URL: (Date, CGImage)] = [:]
  private let appIcon: CGImage?

  init(_ size: CGSize, _ mac: OwnMac) {
    (self.size, self.mac) = (size, mac)
    // The tool is always run from the project.
    let icon = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/AppIcon.icns")
    appIcon = NSImage(contentsOf: icon)?.bestRepresentation(
      for: CGRect(x: 0, y: 0, width: 128, height: 128), context: nil, hints: nil)?
      .cgImage(forProposedRect: nil, context: nil, hints: nil)
  }

  var ground: CGRect { CGRect(x: 0, y: Self.bar, width: size.width, height: size.height - Self.bar - Self.dock) }

  // MARK: Places

  enum DockApp: String, CaseIterable { case finder = "Finder", margin = "margin.", mail = "Mail", trash = "Trash" }

  func place(of app: DockApp) -> CGRect {
    let all = DockApp.allCases
    let index = CGFloat(all.firstIndex(of: app) ?? 0)
    let width = CGFloat(all.count) * 62
    return CGRect(x: size.width / 2 - width / 2 + index * 62 + 5, y: size.height - Self.dock + 8, width: 52, height: 52)
  }

  func dockApp(at place: CGPoint) -> DockApp? {
    DockApp.allCases.first { self.place(of: $0).insetBy(dx: -5, dy: -6).contains(place) }
  }

  /// What is on the desktop: files in columns from the right, as the Mac puts them.
  var icons: [(file: URL, area: CGRect)] {
    let own = mac.files.filter { $0.deletingLastPathComponent().standardizedFileURL == mac.desktop }
    let hasDocuments = mac.files.contains { $0.deletingLastPathComponent().standardizedFileURL == mac.documents }
    let all = own + (hasDocuments ? [mac.documents] : [])
    let rows = max(Int((ground.height - 10) / 108), 1)
    return all.enumerated().map { index, file in
      (
        file,
        CGRect(
          x: size.width - 122 - CGFloat(index / rows) * 118, y: ground.minY + 12 + CGFloat(index % rows) * 108,
          width: 110, height: 100)
      )
    }
  }

  func icon(at place: CGPoint) -> URL? { icons.first { $0.area.contains(place) }?.file }

  /// The names in the bar of menus, with where each one is.
  func titles(_ names: [String]) -> [(name: String, area: CGRect)] {
    var x: CGFloat = 40
    return names.enumerated().map { index, name in
      let font = NSFont.systemFont(ofSize: 13, weight: index == 0 ? .bold : .regular)
      let width = NSAttributedString(string: name, attributes: [.font: font]).size().width + 20
      defer { x += width }
      return (name, CGRect(x: x, y: 0, width: width, height: Self.bar))
    }
  }

  /// The window for saving that hangs from the top of another one, and what is in it.
  func panel(_ part: PanelPart, over window: CGRect) -> (whole: CGRect, part: CGRect, cancel: CGRect, save: CGRect) {
    let size = CGSize(width: max(part.size.width, 420) + 20, height: part.size.height + 150)
    let whole = CGRect(
      x: (window.midX - size.width / 2).rounded(), y: window.minY + 40, width: size.width, height: size.height)
    return (
      whole,
      CGRect(
        x: (whole.midX - part.size.width / 2).rounded(), y: whole.minY + 92, width: part.size.width,
        height: part.size.height),
      CGRect(x: whole.maxX - 190, y: whole.maxY - 44, width: 80, height: 28),
      CGRect(x: whole.maxX - 100, y: whole.maxY - 44, width: 80, height: 28)
    )
  }

  // MARK: Drawing

  enum Layer {
    case window(CGImage, CGRect)
    case viewer(Viewer, CGRect)
    case panel(PanelPart, CGImage, name: String, button: String, over: CGRect)
  }

  func draw(_ layers: [Layer], menus: [String], appIsOpen: Bool, clock: String) -> CGImage? {
    guard let context = Sight.canvas(Int(size.width * 2), Int(size.height * 2)) else { return nil }
    context.scaleBy(x: 2, y: 2)
    drawGround(context)
    for icon in icons { draw(icon.file, in: icon.area, context) }
    for layer in layers {
      switch layer {
      case .window(let picture, let area): draw(picture, in: area, context)
      case .viewer(let viewer, let area): viewer.draw(in: up(area), of: context)
      case .panel(let part, let picture, let name, let button, let over):
        draw(part, picture, name, button, over: over, context)
      }
    }
    drawBar(menus, clock, context)
    drawDock(appIsOpen, context)
    return context.makeImage()
  }

  /// The same area, counted from the bottom left.
  private func up(_ area: CGRect) -> CGRect {
    CGRect(x: area.minX, y: size.height - area.maxY, width: area.width, height: area.height)
  }

  private func drawGround(_ context: CGContext) {
    let colours = [
      CGColor(srgbRed: 0.30, green: 0.42, blue: 0.58, alpha: 1),
      CGColor(srgbRed: 0.66, green: 0.71, blue: 0.76, alpha: 1),
    ]
    guard let blend = CGGradient(colorsSpace: context.colorSpace, colors: colours as CFArray, locations: nil) else {
      return
    }
    context.drawLinearGradient(blend, start: CGPoint(x: 0, y: size.height), end: .zero, options: [])
  }

  private func drawBar(_ menus: [String], _ clock: String, _ context: CGContext) {
    let bar = up(CGRect(x: 0, y: 0, width: size.width, height: Self.bar))
    context.setFillColor(CGColor(gray: 0.96, alpha: 0.94))
    context.fill(bar)
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    context.fillEllipse(in: CGRect(x: 18, y: bar.midY - 6, width: 12, height: 12))
    for (index, title) in titles(menus).enumerated() {
      Lettering.draw(
        title.name, .systemFont(ofSize: 13, weight: index == 0 ? .bold : .regular), 0.1,
        middle: CGPoint(x: title.area.midX, y: bar.midY), in: context)
    }
    Lettering.draw(clock, .systemFont(ofSize: 13), 0.1, middle: CGPoint(x: size.width - 40, y: bar.midY), in: context)
  }

  private func drawDock(_ appIsOpen: Bool, _ context: CGContext) {
    let all = DockApp.allCases.map { up(place(of: $0)) }
    let plate = all.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -10, dy: -7)
    context.addPath(CGPath(roundedRect: plate, cornerWidth: 16, cornerHeight: 16, transform: nil))
    context.setFillColor(CGColor(gray: 0.92, alpha: 0.55))
    context.fillPath()
    for (app, area) in zip(DockApp.allCases, all) {
      context.saveGState()
      let shape = CGPath(roundedRect: area.insetBy(dx: 3, dy: 3), cornerWidth: 11, cornerHeight: 11, transform: nil)
      switch app {
      case .margin:
        if let appIcon { context.draw(appIcon, in: area) }
      case .finder, .mail:
        context.addPath(shape)
        context.setFillColor(
          app == .mail
            ? CGColor(srgbRed: 0.16, green: 0.55, blue: 0.95, alpha: 1)
            : CGColor(srgbRed: 0.36, green: 0.70, blue: 0.96, alpha: 1))
        context.fillPath()
        context.setStrokeColor(CGColor(gray: app == .mail ? 1 : 0.12, alpha: 1))
        context.setLineWidth(2)
        if app == .mail {
          let letter = area.insetBy(dx: 12, dy: 16)
          context.stroke(letter)
          context.addLines(between: [
            CGPoint(x: letter.minX, y: letter.maxY), CGPoint(x: letter.midX, y: letter.midY - 2),
            CGPoint(x: letter.maxX, y: letter.maxY),
          ])
        } else {
          context.addLines(between: [
            CGPoint(x: area.minX + 18, y: area.maxY - 16), CGPoint(x: area.minX + 18, y: area.maxY - 23),
          ])
          context.strokePath()
          context.addLines(between: [
            CGPoint(x: area.maxX - 18, y: area.maxY - 16), CGPoint(x: area.maxX - 18, y: area.maxY - 23),
          ])
          context.strokePath()
          context.addArc(
            center: CGPoint(x: area.midX, y: area.midY + 2), radius: 13, startAngle: .pi * 1.2, endAngle: .pi * 1.8,
            clockwise: false)
        }
        context.strokePath()
      case .trash:
        let bin = area.insetBy(dx: 13, dy: 8)
        context.setFillColor(CGColor(gray: 0.97, alpha: 0.75))
        context.fill(bin)
        context.setStrokeColor(CGColor(gray: 0.55, alpha: 1))
        context.stroke(bin)
      }
      context.restoreGState()
      if app == .margin && appIsOpen || app == .finder {
        context.setFillColor(CGColor(gray: 0.15, alpha: 1))
        context.fillEllipse(in: CGRect(x: area.midX - 2, y: area.minY - 6, width: 4, height: 4))
      }
    }
  }

  private func draw(_ picture: CGImage, in area: CGRect, _ context: CGContext) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 34, color: CGColor(gray: 0, alpha: 0.5))
    context.draw(picture, in: up(area))
    context.restoreGState()
  }

  private func draw(_ file: URL, in area: CGRect, _ context: CGContext) {
    let area = up(area)
    let room = CGRect(x: area.midX - 32, y: area.maxY - 64, width: 64, height: 60)
    if file.hasDirectoryPath {
      let folder = room.insetBy(dx: 2, dy: 8)
      context.setFillColor(CGColor(srgbRed: 0.36, green: 0.68, blue: 0.92, alpha: 1))
      context.addPath(
        CGPath(
          roundedRect: CGRect(x: folder.minX, y: folder.midY, width: 26, height: folder.height / 2 + 5), cornerWidth: 4,
          cornerHeight: 4, transform: nil))
      context.addPath(CGPath(roundedRect: folder, cornerWidth: 5, cornerHeight: 5, transform: nil))
      context.fillPath()
    } else if let picture = picture(of: file) {
      let scale = min(room.width / CGFloat(picture.width), room.height / CGFloat(picture.height))
      let own = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
      let place = CGRect(x: room.midX - own.width / 2, y: room.minY, width: own.width, height: own.height)
      context.saveGState()
      context.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: CGColor(gray: 0, alpha: 0.5))
      context.draw(picture, in: place)
      context.restoreGState()
    }
    Lettering.draw(
      file.lastPathComponent, .systemFont(ofSize: 12, weight: .medium), 1,
      middle: CGPoint(x: area.midX, y: area.maxY - 82),
      most: 106, lines: 2, hasShadow: true, in: context)
  }

  /// The first page, as Finder shows it.
  private func picture(of file: URL) -> CGImage? {
    let changed =
      (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date ?? .distantPast
    if let known = little[file], known.0 == changed { return known.1 }
    guard let context = Sight.canvas(128, 128) else { return nil }
    var made: CGImage?
    // A page draws nothing once its document is gone.
    let document = PDFDocument(url: file)
    if let page = document?.page(at: 0) {
      made = page.thumbnail(of: CGSize(width: 128, height: 128), for: .cropBox).cgImage(
        forProposedRect: nil, context: nil, hints: nil)
    } else if let image = NSImage(contentsOf: file) {
      made = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    } else {
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(x: 16, y: 0, width: 96, height: 128))
      context.setFillColor(CGColor(gray: 0.7, alpha: 1))
      for row in 0..<8 { context.fill(CGRect(x: 28, y: 106 - row * 12, width: row % 3 == 2 ? 40 : 70, height: 4)) }
      made = context.makeImage()?.cropping(to: CGRect(x: 16, y: 0, width: 96, height: 128))
    }
    withExtendedLifetime(document) {}
    if let made { little[file] = (changed, made) }
    return made
  }

  private func draw(
    _ part: PanelPart, _ picture: CGImage, _ name: String, _ button: String, over window: CGRect, _ context: CGContext
  ) {
    let all = panel(part, over: window)
    let whole = up(all.whole)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: CGColor(gray: 0, alpha: 0.5))
    context.setFillColor(CGColor(gray: 0.95, alpha: 1))
    context.addPath(CGPath(roundedRect: whole, cornerWidth: 12, cornerHeight: 12, transform: nil))
    context.fillPath()
    context.restoreGState()
    let field = CGRect(x: whole.minX + 120, y: whole.maxY - 48, width: whole.width - 160, height: 24)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(field)
    context.setStrokeColor(CGColor(gray: 0.7, alpha: 1))
    context.stroke(field)
    Lettering.draw(
      name, .systemFont(ofSize: 13), 0.1, middle: CGPoint(x: field.midX, y: field.midY), most: field.width - 10,
      in: context)
    Lettering.draw(
      "Save As:", .systemFont(ofSize: 13), 0.2, middle: CGPoint(x: whole.minX + 78, y: field.midY), in: context)
    Lettering.draw(
      "Where:   Desktop", .systemFont(ofSize: 13), 0.2, middle: CGPoint(x: whole.minX + 132, y: field.midY - 32),
      in: context)
    context.draw(picture, in: up(all.part))
    for (words, area, isMain) in [("Cancel", all.cancel, false), (button, all.save, true)] {
      let area = up(area)
      context.addPath(CGPath(roundedRect: area, cornerWidth: 6, cornerHeight: 6, transform: nil))
      context.setFillColor(
        isMain ? CGColor(srgbRed: 0.04, green: 0.48, blue: 1, alpha: 1) : CGColor(gray: 0.85, alpha: 1))
      context.fillPath()
      Lettering.draw(
        words, .systemFont(ofSize: 13), isMain ? 1 : 0.1, middle: CGPoint(x: area.midX, y: area.midY), in: context)
    }
  }
}
