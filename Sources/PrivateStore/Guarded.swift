import os

/// A value that only one thread at a time can touch. `Synchronization.Mutex` needs macOS 15.
struct Guarded<Value: Sendable>: Sendable {
  private let lock: OSAllocatedUnfairLock<Value>

  init(_ value: Value) { lock = OSAllocatedUnfairLock(initialState: value) }

  func use<Result: Sendable>(_ body: @Sendable (inout Value) throws -> Result) rethrows -> Result {
    try lock.withLock(body)
  }
}
