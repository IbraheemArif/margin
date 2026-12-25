import SwiftUI

/// Where the notes can be seen: they fade out under the head, and above the foot when it says something.
struct NotesWindow: View {
  /// From the foot of the head to where the notes are whole.
  static let softness = NoteLayout.underHead

  let head: CGFloat
  let foot: CGFloat
  let isSoft: Bool

  var body: some View {
    VStack(spacing: 0) {
      Color.clear.frame(height: head - 8)
      edge(from: .top).frame(height: 8 + Self.softness)
      Color.black
      if foot > 0 {
        edge(from: .bottom).frame(height: foot * 0.25)
        Color.clear.frame(height: foot * 0.75)
      }
    }
  }

  @ViewBuilder private func edge(from side: UnitPoint) -> some View {
    if isSoft {
      LinearGradient(colors: [.clear, .black], startPoint: side, endPoint: side == .top ? .bottom : .top)
    } else {
      Color.black
    }
  }
}
