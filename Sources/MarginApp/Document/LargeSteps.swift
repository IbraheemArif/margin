import MarginCore

// One step that is about thousands of places, such as blacking out everything that was found in a book, or undoing that.
// It is worked out aside, on a copy of the pages, and comes back all at once. Until then nothing has happened: what is kept
// meanwhile is the document as it was, and half of a step is nowhere.
//
// It was asked for, so it is done. Nobody can refuse it any more, whatever they press next, and Undo takes it back.
// Whoever goes by the pages, puts others in their place, or lets go of the document, has it finished first.

/// A step that is being worked out.
struct LargeStep {
  let task: Task<Void, Never>
  /// Does it here and now, for whoever can't wait for it.
  let atOnce: @MainActor () -> Void
}

extension DocumentModel {
  /// As many changes as are done in much less than the time between two pictures on the screen.
  static let mostAtOnce = 500

  /// Changes the pages like `change`, and works it out aside if it is a lot.
  ///
  /// - Parameters:
  ///   - count: How many changes it is, about.
  ///   - begins: Called right before the pages change.
  ///   - done: Called right after that, with what `work` returned, or nil if it couldn't be done.
  func change<Result: Sendable>(
    many count: Int, moves: Bool = false, as begins: @escaping @MainActor () -> Void = {},
    _ work: @escaping @Sendable (inout Packet) throws -> Result, then done: @escaping @MainActor (Result?) -> Void
  ) {
    let atOnce: @MainActor () -> Void = { [weak self] in
      begins()
      var result: Result?
      self?.change(moves: moves) { result = try work(&$0) }
      done(result)
    }
    finishLargeStep()
    guard count > Self.mostAtOnce else { return atOnce() }
    let before = packet
    let task = Task { [weak self] in
      let after = await Task.detached(priority: .userInitiated) {
        var packet = before
        let result = Swift.Result { try work(&packet) }
        return (packet: packet, result: result)
      }.value
      // Whatever else changes the pages has this done first, see `edit`.
      guard let self, !Task.isCancelled else { return }
      largeStep = nil
      begins()
      var result: Result?
      change(moves: moves) {
        $0 = after.packet
        result = try after.result.get()
      }
      done(result)
    }
    largeStep = LargeStep(task: task, atOnce: atOnce)
  }

  /// Does at once what is still being worked out. Nobody who has asked for a black area may get a copy without it, and
  /// what somebody does next comes after it.
  func finishLargeStep() {
    guard let step = largeStep else { return }
    largeStep = nil
    step.task.cancel()
    step.atOnce()
  }

  /// Returns when everything that was asked for up to now is done and safe. Right after it nothing is waiting: a step that
  /// began while something was being saved is finished and saved as well.
  func finishAndSettle() async throws {
    repeat {
      finishLargeStep()
      try await saver.settle()
    } while largeStep != nil
  }
}
