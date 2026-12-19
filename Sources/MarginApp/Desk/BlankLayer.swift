import AppKit
import MarginCore
import MarginUI

/// The light green that says where to write, under what is written there.
@MainActor
final class BlankLayer {
  struct Look: Equatable {
    enum State: Equatable {
      case waiting
      /// The pointer is on its note.
      case pointed
      /// It is being filled in.
      case active
    }

    var blank: FormBlank
    var state: State
  }

  let layer = StillLayer()
  private let ground = CAGradientLayer()
  private let foot = StillLayer()
  private var look: Look?

  init() {
    ground.actions = ["bounds": NSNull(), "position": NSNull(), "colors": NSNull()]
    layer.addSublayer(ground)
    layer.addSublayer(foot)
    foot.backgroundColor = Palette.find.cgColor
  }

  func show(_ look: Look, on page: CGSize) {
    guard look != self.look || layer.frame.isEmpty else { return }
    self.look = look
    let area = look.blank.area
    layer.frame = CGRect(
      x: area.minX, y: page.height - area.maxY, width: area.width, height: area.height)
    ground.frame = layer.bounds
    let strength: (Double, Double) =
      switch look.state {
      case .waiting: (0.07, 0.17)
      case .pointed: (0.16, 0.26)
      case .active: (0.15, 0.15)
      }
    ground.colors = [strength.0, strength.1].map { Palette.blank.opacity($0).cgColor }
    foot.isHidden = look.state != .active
    foot.frame = CGRect(x: 0, y: area.height, width: area.width, height: 2.2)
  }
}

extension Palette {
  /// The ground of a blank, lighter than the line under it.
  static let blank = Tint(0x3A7A5E)
}
