import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// All pages at a glance, over the whole window: to find one, and to put them in another order.
struct GridPart: View {
  let model: DocumentModel

  var body: some View {
    ZStack {
      if model.gridIsOpen {
        ScrollViewReader { proxy in
          ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 220), spacing: 26)], spacing: 28) {
              ForEach(Array(model.packet.pages.enumerated()), id: \.element.id) { index, page in
                GridPage(
                  page: page, number: index + 1, isCurrent: page.id == model.currentPage,
                  isChosen: model.selectedPages.contains(page.id)
                ) { isAdding in
                  if isAdding {
                    model.select(pages: model.selectedPages.symmetricDifference([page.id]))
                  } else {
                    model.gridIsOpen = false
                    model.go(to: page.id)
                  }
                }
                .id(page.id)
                .draggable(page.id.uuidString)
                .dropDestination(for: String.self) { ids, _ in move(ids, before: index) }
                .contextMenu { StripMenu(model: model, pages: chosen(with: page.id)) }
              }
            }
            .padding(EdgeInsets(top: 28, leading: 40, bottom: 120, trailing: 40))
          }
          .onAppear { if let page = model.currentPage { proxy.scrollTo(page, anchor: .center) } }
        }
        .background(Palette.desk.color)
        .answersToPointer()
        .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(.easeOut(duration: 0.18), value: model.gridIsOpen)
    .environment(\.colorScheme, .dark)
  }

  /// A page that is among the chosen ones stands for all of them.
  private func chosen(with id: Page.ID) -> [Page.ID] {
    let chosen = model.selectedPages.contains(id) ? model.selectedPages : [id]
    return model.packet.pages.map(\.id).filter(chosen.contains)
  }

  private func move(_ ids: [String], before index: Int) -> Bool {
    guard model.sheet == nil, let id = ids.first.flatMap(UUID.init(uuidString:)), model.page(id) != nil else {
      return false
    }
    let moving = chosen(with: id)
    let gap = model.packet.pages[..<index].count { !moving.contains($0.id) }
    model.movePages(moving, to: gap)
    return true
  }
}

private struct GridPage: View {
  let page: Page
  let number: Int
  let isCurrent: Bool
  let isChosen: Bool
  /// - Parameter isAdding: With Command it is chosen, and the grid stays.
  let onPress: (_ isAdding: Bool) -> Void

  @State private var picture: CGImage?
  @State private var isHovered = false

  var body: some View {
    VStack(spacing: 8) {
      ZStack {
        Color.white
        if let picture { Image(decorative: picture, scale: 2).resizable().interpolation(.high) }
      }
      .aspectRatio(page.size.width / max(page.size.height, 1), contentMode: .fit)
      .overlay {
        Rectangle().strokeBorder(Palette.sage.color, lineWidth: isCurrent || isChosen ? 3 : isHovered ? 1.5 : 0)
      }
      .shadow(color: .black.opacity(0.35), radius: 7, y: 3)
      Text("\(number)")
        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular).monospacedDigit())
        .foregroundStyle((isCurrent ? Palette.text : Palette.sage).color)
    }
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .onTapGesture { onPress(NSEvent.modifierFlags.contains(.command)) }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Words.current.pages.page(number))
    .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { onPress(false) }
    .task(id: Face(look: page.look, marks: page.marks)) { picture = await Self.draw(page) ?? picture }
  }

  private struct Face: Equatable {
    let look: Page.Look
    let marks: [Mark]
  }

  nonisolated private static func draw(_ page: Page) async -> CGImage? {
    await Task.detached(priority: .userInitiated) {
      let width = 400
      let scale = CGFloat(width) / max(page.size.width, 1)
      let height = Int((page.size.height * scale).rounded())
      guard height > 0, height < 8_000, !Task.isCancelled, let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      context.scaleBy(x: scale, y: scale)
      page.draw(in: context)
      return context.makeImage()
    }.value
  }
}
