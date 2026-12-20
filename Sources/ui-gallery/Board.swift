import MarginUI
import SwiftUI

/// A sheet of samples with a name beside each.
struct Board<Content: View>: View {
  let ground: Ground
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 28) { content }
      .padding(36)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(
        ground == .green ? Palette.raised.color : ground == .warm ? Palette.margin.color : Palette.paper.color
      )
      .environment(\.colorScheme, ground == .green ? .dark : .light)
  }
}

struct Sample<Content: View>: View {
  let name: String
  var ground = Ground.green
  @ViewBuilder let content: Content

  init(_ name: String, on ground: Ground = .green, @ViewBuilder content: () -> Content) {
    self.name = name
    self.ground = ground
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(name)
        .font(.system(size: 11))
        .foregroundStyle((ground == .green ? Palette.softOnRaised : Palette.paperSoft).color)
      content
    }
  }
}
