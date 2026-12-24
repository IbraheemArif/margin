import AppKit
import CoreGraphics
import Foundation
import MarginCore

// Doing several things on the pages one after another, where one can see each of them being done.

/// One thing that is put on a page.
struct WalkStep {
  let page: Page.ID
  /// What it will look like, for writing it out.
  let mark: Mark
  let put: @MainActor () -> Void

  /// What somebody looks at meanwhile: the words themselves, and not all of a blank that is as wide as the page.
  var focus: CGRect {
    guard case .letters(let runs, let size, let angle)? = mark.answer?.place, abs(angle) < 0.3, let first = runs.first
    else { return mark.frame }
    let font = Lettering.font(ofSize: size, mark.answer?.look) as NSFont
    return runs.reduce(CGRect(origin: first.origin, size: .zero)) { area, run in
      let width = (run.text as NSString).size(withAttributes: [.font: font]).width
      return area.union(CGRect(x: run.origin.x, y: run.origin.y - size * 0.25, width: width, height: size * 1.2))
    }
  }
}

extension DocumentModel {
  /// Until the last thing is put and has been seen.
  var isWalking: Bool { walkDone != nil }

  /// Goes to each place and writes there, so that nobody has to look for what was done. A press or a key does the rest
  /// at once.
  func walk(_ steps: [WalkStep], then done: @escaping @MainActor () -> Void) {
    hurry()
    guard !steps.isEmpty else { return done() }
    (stepsLeft, walkDone) = (steps, done)
    guard let desk else { return hurry() }
    // With many of them each is quicker, so that nobody waits long.
    let pace = min(max(10 / Double(steps.count), 0.4), 1)
    desk.beginCloseUp(of: steps.map { ($0.page, $0.focus) })
    walking = Task { [weak self] in
      for step in steps {
        guard let self, !Task.isCancelled else { return }
        // The eye arrives a little later than the paper.
        let way = desk.fly(to: step.page, step.focus, pace: pace)
        try? await Task.sleep(for: .seconds(way + 0.1 * pace))
        guard !Task.isCancelled else { return }
        await desk.write(step.mark, on: step.page, for: (step.mark.isSignature ? 1.1 : 0.65) * pace)
        guard !Task.isCancelled else { return }
        self.stepsLeft.removeFirst()
        step.put()
        desk.closeUpWrote()
        try? await Task.sleep(for: .seconds(0.32 * pace))
      }
      guard !Task.isCancelled else { return }
      desk.endCloseUp(isGentle: true)
      self?.endWalk()
    }
  }

  /// Does at once whatever is left of it, also if that is only the way back.
  func hurry() {
    finishLargeStep()
    let (left, done) = (stepsLeft, walkDone)
    walking?.cancel()
    (stepsLeft, walkDone, walking) = ([], nil, nil)
    for step in left { step.put() }
    desk?.endCloseUp(isGentle: false)
    done?()
  }

  private func endWalk() {
    let done = walkDone
    (walkDone, walking) = (nil, nil)
    done?()
  }
}
