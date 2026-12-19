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
}

extension DocumentModel {
  var isWalking: Bool { !stepsLeft.isEmpty }

  /// Goes to each place and writes there, so that nobody has to look for what was done. A press or a key does the rest
  /// at once.
  func walk(_ steps: [WalkStep], then done: @escaping @MainActor () -> Void) {
    hurry()
    guard !steps.isEmpty else { return done() }
    (stepsLeft, walkDone) = (steps, done)
    guard let desk else { return hurry() }
    // With many of them each is quicker, so that nobody waits long.
    let pace = min(max(7 / Double(steps.count), 0.3), 1)
    walking = Task { [weak self] in
      for step in steps {
        guard let self, !Task.isCancelled else { return }
        desk.reveal(step.page, step.mark.frame.insetBy(dx: -30, dy: -60), isGentle: true)
        let begin = ContinuousClock.now
        while desk.isMoving, begin.duration(to: .now) < .seconds(1.2) {
          try? await Task.sleep(for: .milliseconds(15))
          guard !Task.isCancelled else { return }
        }
        await desk.write(step.mark, on: step.page, for: (step.mark.isSignature ? 0.75 : 0.4) * pace)
        guard !Task.isCancelled else { return }
        self.stepsLeft.removeFirst()
        step.put()
        try? await Task.sleep(for: .seconds(0.16 * pace))
      }
      guard !Task.isCancelled else { return }
      self?.endWalk()
    }
  }

  /// Does at once whatever is left of it.
  func hurry() {
    guard isWalking else { return }
    walking?.cancel()
    let left = stepsLeft
    stepsLeft = []
    for step in left { step.put() }
    endWalk()
  }

  private func endWalk() {
    walking = nil
    let done = walkDone
    walkDone = nil
    done?()
  }
}
