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
    /// Its wash is at half its strength while it waits, because another one is in hand and seen from close by, or because
    /// nobody has to fill it in.
    var isQuiet = false
    /// Its note can't have an arrow, because another blank lies between them. The line says which one is meant.
    var hasLine = false
    /// Somebody asked their Mac for more contrast.
    var hasEdge = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
  }

  let layer = StillLayer()
  private let ground = CAGradientLayer()
  private let foot = StillLayer()
  private var look: Look?

  /// How strong its wash is of what it is by itself, once it has come to rest.
  var strength: Float { ground.opacity }

  init() {
    ground.actions = ["bounds": NSNull(), "position": NSNull(), "colors": NSNull(), "opacity": NSNull()]
    layer.addSublayer(ground)
    layer.addSublayer(foot)
    layer.borderColor = Palette.find.cgColor
  }

  func show(_ look: Look, on page: CGSize) {
    guard look != self.look || layer.frame.isEmpty else { return }
    let wasThere = self.look != nil
    self.look = look
    let area = look.blank.area
    layer.frame = CGRect(
      x: area.minX, y: page.height - area.maxY, width: area.width, height: area.height)
    ground.frame = layer.bounds
    let shades: (Double, Double) =
      switch look.state {
      case .waiting: (0.07, 0.17)
      case .pointed: (0.16, 0.26)
      case .active: (0.15, 0.15)
      }
    ground.colors = [shades.0, shades.1].map { Palette.blank.opacity($0).cgColor }
    foot.isHidden = look.state != .active && !look.hasLine
    foot.backgroundColor = (look.hasLine ? Palette.marginRust : Palette.find).cgColor
    foot.frame = CGRect(x: 0, y: area.height, width: area.width, height: look.hasLine ? 2 : 2.2)
    layer.borderWidth = look.hasEdge ? 1 : 0
    let strength: Float = look.isQuiet && look.state == .waiting ? 0.5 : 1
    guard ground.opacity != strength else { return }
    // It changes while the paper comes close or goes back, in the same time.
    if wasThere {
      let change = CABasicAnimation(keyPath: "opacity")
      change.fromValue = ground.presentation()?.opacity ?? ground.opacity
      change.toValue = strength
      change.duration = Glide.reducesMotion ? Motion.fade : Flight.seconds
      change.timingFunction = CAMediaTimingFunction(name: .easeOut)
      ground.add(change, forKey: "wash")
    }
    ground.opacity = strength
  }
}

extension Palette {
  /// The ground of a blank, lighter than the line under it.
  static let blank = Tint(0x3A7A5E)
}
