import MarginUI
import SwiftUI

struct MessagePart: View {
  let state: WindowState

  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .marginMessage(state.shown) { state.messages.end($0.id, $1) }
  }
}
