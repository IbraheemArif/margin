import SwiftUI

/// The ways to look at the pages.
public enum PagesView: CaseIterable, Sendable {
  case single, one, double, all, dark
}

/// Opens the ways to look at the pages, next to their size.
struct ViewsButton: View {
  let views: @MainActor () -> Set<PagesView>
  let onChoose: (PagesView) -> Void

  @Themed private var theme
  @State private var menu = MenuAnchor()

  var body: some View {
    let words = Words.current.bar
    QuietButton(name: words.views, help: words.viewsHelp, action: show) {
      Icon(.pages, size: theme.icon(18)).foregroundStyle(theme.soft.color)
    }
    .background { MenuAnchorView(anchor: menu) }
  }

  private func show() {
    let words = Words.current.bar
    let now = views()
    func choice(_ view: PagesView, _ title: String) -> MenuAnchor.Item {
      .choice(title, isOn: now.contains(view)) { onChoose(view) }
    }
    menu.show([
      choice(.single, words.singlePages), choice(.one, words.onePage), choice(.double, words.twoPages),
      choice(.all, words.allPages), .divider,
      choice(.dark, words.darkPaper),
    ])
  }
}
