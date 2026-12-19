import Foundation

func encode(_ value: some Encodable) throws -> Data {
  do { return try JSONEncoder().encode(value) } catch { throw StoreProblem.cannotBeEncoded }
}

func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
  // The original error can quote what it was reading.
  do { return try JSONDecoder().decode(type, from: data) } catch { throw StoreProblem.notUnderstood }
}

/// Coders call themselves for every level of nesting, and the threads that tasks and queues run on have
/// so little room that 200 levels would end the app. With this much room the coder's own limit comes
/// first, and that one is an error.
func withRoomToNest<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) throws -> Value {
  let result = Guarded<Result<Value, any Error>?>(nil)
  let isDone = DispatchSemaphore(value: 0)
  let thread = Thread {
    let value = Result { try work() }
    result.use { $0 = value }
    isDone.signal()
  }
  thread.stackSize = 16 << 20
  thread.qualityOfService = .userInitiated
  thread.start()
  isDone.wait()
  guard let value = result.use({ $0 }) else { throw StoreProblem.cannotBeEncoded }
  return try value.get()
}
