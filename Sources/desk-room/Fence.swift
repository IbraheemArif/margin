import Foundation
import MarginApp
import PrivateStore

/// The folders of a Mac that nobody has used before: one person's desktop, documents, store and temporary files.
struct OwnMac {
  let root: URL
  let papers: URL
  /// Where the Mac keeps temporary files for this process, which it doesn't let anybody choose freely.
  let temporaryName: String

  init(behind: URL, papers: URL) {
    root = behind.appending(path: "Mac", directoryHint: .isDirectory)
    self.papers = papers
    temporaryName = "desk-room-" + String(UInt(bitPattern: root.path.hashOfPath), radix: 36)
  }

  private func folder(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }
  var desktop: URL { folder("Desktop") }
  var documents: URL { folder("Documents") }
  var home: URL { folder("Home") }
  /// In it is the store of the app.
  var kept: URL { folder("Kept") }

  func setUp() throws {
    let files = FileManager.default
    try? files.removeItem(at: root)
    for folder in [documents, home, kept] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    // Their own copies, so that nothing that happens here reaches the papers.
    try files.copyItem(at: papers, to: desktop)
  }

  /// Everything on the desktop, and then what is in Documents, with folders in it.
  var files: [URL] {
    func inside(_ folder: URL) -> [URL] {
      let all = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      return (all ?? []).map(\.standardizedFileURL).sorted {
        $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
      }
    }
    return [desktop, documents].flatMap(inside).flatMap { $0.hasDirectoryPath ? [$0] + inside($0) : [$0] }
  }

  /// What the person made is in `copies` by then.
  func clear() {
    try? FileManager.default.removeItem(at: root)
    let place = NSTemporaryDirectory()
    guard place.contains(temporaryName) else { return }
    // One folder in it belongs to macOS and is always empty. Nobody can delete that, so the rest goes one by one.
    for name in (try? FileManager.default.contentsOfDirectory(atPath: place)) ?? [] {
      try? FileManager.default.removeItem(atPath: place + name)
    }
    rmdir(place)
  }
}

extension String {
  /// The same in every process, unlike `hashValue`.
  fileprivate var hashOfPath: Int { utf8.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1) } }
}

/// Keeps the process away from everything that belongs to whoever owns this Mac. macOS itself says no, so it holds also
/// where the room forgot something.
enum Fence: String {
  case stands
  /// The process is inside another one that somebody else has put up, and macOS allows only one.
  case another

  private static let name = "DESK_ROOM_FENCE"
  static var standing: Fence? { ProcessInfo.processInfo.environment[name].flatMap(Fence.init) }

  /// Starts the process once more, inside of it. Settings are given as arguments, because nothing may be written into
  /// those of this Mac: text is drawn without added weight.
  static func goInside(_ mac: OwnMac, into pictures: URL) throws -> Never {
    guard let tool = Bundle.main.executablePath else { stop("Where is the tool?", 1) }
    setenv("CFFIXED_USER_HOME", mac.home.path, 1)
    setenv("DIRHELPER_USER_DIR_SUFFIX", mac.temporaryName, 1)
    let rules = mac.root.appending(path: "fence.sb")
    try profile(mac, pictures, tool).write(to: rules, atomically: true, encoding: .utf8)
    var words = [tool] + CommandLine.arguments.dropFirst() + ["-AppleFontSmoothing", "0"]
    if canStand {
      setenv(name, stands.rawValue, 1)
      words = [sandbox, "-f", rules.path] + words
    } else {
      setenv(name, another.rawValue, 1)
    }
    var all = words.map { strdup($0) } + [nil]
    execv(words[0], &all)
    stop("The room can’t be closed off: \(String(cString: strerror(errno)))", 1)
  }

  private static let sandbox = "/usr/bin/sandbox-exec"

  private static var canStand: Bool {
    let trial = Process()
    trial.executableURL = URL(filePath: sandbox)
    trial.arguments = ["-p", "(version 1)(allow default)", "/usr/bin/true"]
    trial.standardError = FileHandle.nullDevice
    do { try trial.run() } catch { return false }
    trial.waitUntilExit()
    return trial.terminationStatus == 0
  }

  private static func profile(_ mac: OwnMac, _ pictures: URL, _ tool: String) -> String {
    let home = getpwuid(getuid()).flatMap(\.pointee.pw_dir).map { String(cString: $0) } ?? "/Users"
    func quoted(_ path: String) -> String {
      let real = URL(filePath: path).resolvingSymlinksInPath().path
      let whole = real.hasPrefix("/tmp/") || real.hasPrefix("/var/") ? "/private" + real : real
      return "\"" + whole.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }
    let own = [mac.root.deletingLastPathComponent().path, pictures.path].map { "(subpath \(quoted($0)))" }
    let theirs = [
      "Desktop", "Documents", "Downloads", "Library/Application Support", "Library/Containers",
      "Library/Group Containers",
      "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Mobile Documents",
    ].map { "(subpath \(quoted(home + "/" + $0)))" }
    let services = [
      "com.apple.SecurityServer", "com.apple.securityd.xpc", "com.apple.scopedbookmarksagent.xpc",
      "com.apple.coreservices.sharedfilelistd.xpc", "com.apple.usernoted.client",
      "com.apple.usernotifications.usernotificationservice",
      "com.apple.audio.SystemSoundServer-OSX", "com.apple.audio.systemsoundserver", "com.apple.audio.audiohald",
      "com.apple.audio.coreaudiod",
    ].map { "(global-name \"\($0)\")" }
    return """
      (version 1)
      (allow default)
      (deny file-write*)
      (allow file-write* \(own.joined(separator: " ")) (literal "/dev/null") (literal "/dev/dtracehelper")
        (regex #"^/private/var/folders/.*/\(mac.temporaryName)"))
      (deny file-read* \(theirs.joined(separator: " ")))
      (allow file-read* \(own.joined(separator: " ")) (subpath \(quoted(mac.papers.path))) (literal \(quoted(tool))))
      (deny user-preference-write)
      (deny mach-lookup \(services.joined(separator: " ")))
      (deny lsopen)
      (deny appleevent-send)
      (deny process-fork)
      (deny network*)
      (allow network* (local ip "localhost:*"))
      (allow network* (literal "/private/var/run/syslog"))
      """
  }
}

/// Settings that are gone with the process.
final class SettingsInMemory: UserDefaults {
  private let lock = NSLock()
  nonisolated(unsafe) private var kept: [String: Any] = [:]

  override func object(forKey name: String) -> Any? { lock.withLock { kept[name] } }
  override func data(forKey name: String) -> Data? { object(forKey: name) as? Data }
  override func set(_ value: Any?, forKey name: String) { lock.withLock { kept[name] = value } }
  override func set(_ value: Bool, forKey name: String) { set(value as Any, forKey: name) }
  override func removeObject(forKey name: String) { lock.withLock { kept[name] = nil } }
}
