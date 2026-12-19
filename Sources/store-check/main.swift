import Foundation
import PrivateStore

// For developers. The tests run this as a second process, and kill it half way through a save. People
// run `measure`, Scripts/check-keychain.sh runs `keychain`, and Scripts/check-files.sh runs `files`.
// Nothing here is part of the app.

/// A stand-in for the app's state: a number to recognise it by, and something to make it large.
struct CheckState: Codable, Equatable, Sendable {
  var number: Int
  var filler = Data()
}

struct Anything: Codable, Sendable {}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

/// Written at once, so that the parent sees every line this process got to, also if it is killed.
func say(_ line: String) { FileHandle.standardOutput.write(Data("\(line)\n".utf8)) }

struct Arguments {
  private var rest = ArraySlice(CommandLine.arguments.dropFirst())

  mutating func next(_ name: String) -> String {
    guard let value = rest.popFirst() else { fail("Missing: \(name)") }
    return value
  }

  var last: String? { rest.last }

  mutating func number(_ name: String) -> Int {
    guard let value = Int(next(name)) else { fail("Not a number: \(name)") }
    return value
  }
}

func key(_ hex: String) -> KeyInMemory {
  let digits = Array(hex)
  let bytes = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
  return KeyInMemory(Data(bytes))
}

func opened(_ path: String) throws -> OpenedFile {
  let url = URL(filePath: path)
  return try OpenedFile(url: url, contents: Data(contentsOf: url))
}

func work(in store: PrivateStore, on file: OpenedFile) async throws -> DocumentWork<CheckState> {
  if case .same(let document) = try await store.find(file) {
    return try await store.resume(document.id, in: file)
  }
  return try await store.begin(file)
}

var arguments = Arguments()
let command = arguments.next("command")
do {
  switch command {
  case "save-loop":
    // Saves 1, 2, 3 and so on until it is killed, and says each one once it is safe.
    let store = try await PrivateStore.open(
      at: URL(filePath: arguments.next("folder")), keys: key(arguments.next("key")))
    let work = try await work(in: store, on: try opened(arguments.next("file")))
    let filler = Data(repeating: 0x5A, count: arguments.number("filler"))
    var number = work.restored?.number ?? 0
    while true {
      number += 1
      work.update(CheckState(number: number, filler: filler))
      try await work.flush()
      say("\(number)")
    }

  case "die-at":
    // Does one thing and kills itself at one exact moment of it.
    let folder = URL(filePath: arguments.next("folder"))
    let keys = key(arguments.next("key"))
    let file = try opened(arguments.next("file"))
    let action = arguments.next("action")
    guard let kind = Kind.allCases.first(where: { "\($0)" == action.split(separator: ":").last.map(String.init) })
    else {
      fail("No such kind")
    }
    guard let step = WriteStep(rawValue: arguments.next("step")) else { fail("No such step") }
    let skip = arguments.number("how many to let through")
    let count = Count()
    var options = PrivateStore.Options()
    options.step = {
      guard $0 == kind, $1 == step, count.next() > skip else { return }
      kill(getpid(), SIGKILL)
      // Another thread may be the one that gets the signal, and this one must not go on meanwhile.
      while true { sleep(1) }
    }

    let store = try await PrivateStore.open(at: folder, keys: keys, options: options)
    switch action.split(separator: ":").first.map(String.init) {
    case "save":
      let work = try await work(in: store, on: file)
      work.update(CheckState(number: (work.restored?.number ?? 0) + 1))
      try await work.flush()
    case "attach":
      let work = try await work(in: store, on: file)
      _ = try await work.attach(Data(repeating: 1, count: 3_000_000), named: "added.pdf")
    case "forget":
      guard case .same(let document) = try await store.find(file) else { fail("Nothing to forget") }
      try await store.forget(document.id)
    case "forget-everything": try await store.forgetEverything()
    default: fail("No such action")
    }
    say("survived")

  case "add-details":
    let store = try await PrivateStore.open(
      at: URL(filePath: arguments.next("folder")), keys: key(arguments.next("key")))
    let name = arguments.next("name")
    for number in 0..<arguments.number("count") {
      try await store.changeDetails { $0.list.append(Detail(.own, "\(number)", label: name)) }
    }

  case "hold-existing":
    // Keeps a document open until it is killed, whatever kind of state it has.
    let store = try await PrivateStore.open(
      at: URL(filePath: arguments.next("folder")), keys: key(arguments.next("key")))
    let file = try opened(arguments.next("file"))
    guard case .same(let document) = try await store.find(file) else { fail("Nothing to open") }
    let work = try await store.resume(document.id, in: file, as: Anything.self)
    say("open")
    try await Task.sleep(for: .seconds(60))
    _ = work

  case "hold":
    // Keeps a new document open until it is killed.
    let store = try await PrivateStore.open(
      at: URL(filePath: arguments.next("folder")), keys: key(arguments.next("key")))
    let work = try await work(in: store, on: try opened(arguments.next("file")))
    say("open")
    try await Task.sleep(for: .seconds(60))
    _ = work

  case "forget-everything":
    let store = try await PrivateStore.open(
      at: URL(filePath: arguments.next("folder")), keys: key(arguments.next("key")))
    try await store.forgetEverything()

  case "keychain":
    try await checkKeychain(arguments.next("action"), service: arguments.next("service"))

  case "files":
    FilesCheck.run(arguments.next("action"), key: key(arguments.next("key")))

  case "measure":
    try await Measurements(in: URL(filePath: arguments.last ?? NSTemporaryDirectory())).run()

  default: fail("Use: store-check measure")
  }
} catch {
  fail("\(error)")
}
