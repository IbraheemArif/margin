import SwiftUI

/// Takes the place of the tray while a page is cropped.
public struct CropBar: View {
  private let pages: Int
  private let onCrop: (_ isEverywhere: Bool) -> Void
  private let onCancel: () -> Void

  public init(pages: Int, onCrop: @escaping (_ isEverywhere: Bool) -> Void, onCancel: @escaping () -> Void) {
    self.pages = pages
    self.onCrop = onCrop
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.pages
    HStack(spacing: 8) {
      MarginButton(words.cropThis, kind: .cream) { onCrop(false) }
      if pages > 1 { MarginButton(words.cropAll(pages), kind: .outlineOnGreen) { onCrop(true) } }
      MarginButton(Words.current.margin.cancel, kind: .outlineOnGreen, action: onCancel)
    }
    .padding(Measure.panelPadding)
    .background { TrayPlate(corner: Corner.panel) }
    .answersToPointer()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.crop)
  }
}
