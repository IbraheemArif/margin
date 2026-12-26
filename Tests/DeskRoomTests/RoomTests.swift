import AppKit
import Foundation
import PDFKit
import Security
import Testing

@Suite("The room", .serialized)
struct RoomTests {
  // MARK: What it may never touch

  /// Whatever of this Mac could show that somebody has used the app here.
  private struct Traces: Equatable {
    var clipboard = 0
    var clipboardKinds: [String] = []
    var settings: [String: Date] = [:]
    var stores: [String: Date] = [:]
    var keys: [String] = []

    /// Only how things are called and when they changed. Nothing that belongs to anybody is read.
    static func now() -> Traces {
      var all = Traces()
      all.clipboard = NSPasteboard.general.changeCount
      all.clipboardKinds = NSPasteboard.general.types?.map(\.rawValue) ?? []
      let library = URL(filePath: String(cString: getpwuid(getuid()).pointee.pw_dir)).appending(path: "Library")
      func isOurs(_ name: String) -> Bool {
        ["margin", "desk-room", "desk_room"].contains { name.lowercased().contains($0) }
      }
      func changed(_ file: URL) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date ?? .distantPast
      }
      func ours(in folder: String) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: library.appending(path: folder).path)) ?? []
        return names.filter(isOurs).map { library.appending(path: folder).appending(path: $0) }
      }
      for file in ours(in: "Preferences") { all.settings[file.path] = changed(file) }
      for folder in ["Application Support", "Saved Application State", "Caches", "Containers", "Application Scripts"] {
        for place in ours(in: folder) {
          all.stores[place.path] = changed(place)
          let inside = FileManager.default.enumerator(atPath: place.path)
          var count = 0
          while folder != "Containers", let name = inside?.nextObject() as? String, count < 5_000 {
            all.stores[place.path + "/" + name] = changed(place.appending(path: name))
            count += 1
          }
        }
      }
      var found: CFTypeRef?
      let question: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true,
        kSecUseAuthenticationUI: kSecUseAuthenticationUISkip,
      ]
      SecItemCopyMatching(question as CFDictionary, &found)
      let items = found as? [[String: Any]] ?? []
      all.keys = items.compactMap { item in
        let name = item[kSecAttrService as String] as? String ?? ""
        return isOurs(name) ? "\(name) \(item[kSecAttrModificationDate as String] ?? "")" : nil
      }.sorted()
      return all
    }
  }

  private func contents(of folder: URL) throws -> [String: Data] {
    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .reduce(into: [:]) { $0[$1.lastPathComponent] = try Data(contentsOf: $1) }
  }

  @Test("A whole job leaves nothing on this Mac, and the papers are as they were")
  func isolation() async throws {
    let before = Traces.now()
    let room = try await OpenRoom()
    defer { room.close() }
    let papers = try contents(of: room.papers)
    try await room.say("open", "New patient.pdf")
    try await room.see("left to fill")
    // Something is typed, and copied and cut the way people do. Without the words this would prove nothing.
    try await room.say("key", "Tab")
    try await room.say("type", "Nora Ellis")
    try await room.see("Nora Ellis")
    try await room.say("key", "cmd+a")
    try await room.say("key", "cmd+c")
    try await room.say("choose", "Edit > Select All")
    try await room.say("choose", "Edit > Copy")
    // The settings write as well.
    try await room.say("key", "cmd+,")
    try await room.say("key", "cmd+w")
    try await room.say("key", "cmd+f")
    try await room.say("type", "patient")
    try await room.say("key", "cmd+a")
    try await room.say("key", "cmd+x")
    try await save(in: room)
    #expect(FileManager.default.fileExists(atPath: room.behind.appending(path: "Mac/Desktop/Mine.pdf").path))
    try await room.say("choose", "margin. > Quit margin.")
    try await room.say("open", "margin.")
    try await room.say("leave")
    try await room.waitUntilClosed()
    #expect(Traces.now() == before)
    #expect(try contents(of: room.papers) == papers)
    // What was kept for the person is gone with them.
    #expect(!FileManager.default.fileExists(atPath: room.behind.appending(path: "Mac").path))
    let first = try #require(try room.log().first)
    // Inside of another fence macOS allows none, and then the room has only its own care.
    #expect(["stands", "another"].contains(first["fence"] as? String))
  }

  /// From an open document to a file on the desktop.
  private func save(in room: OpenRoom) async throws {
    var answer = try await room.say("choose", "File > Save a Copy…")
    // The copy takes as long as it takes, on a Mac that does a hundred other things meanwhile.
    let end = ContinuousClock.now + .seconds(180)
    while !answer.contains("for saving"), ContinuousClock.now < end {
      // The last look has *Save…*, and the first time it is asked about a folder.
      let sheet = try room.last("sheet") as? String ?? ""
      if sheet == "last look, working" {
        try await Task.sleep(for: .milliseconds(500))
        answer = try await room.say("look")
        continue
      }
      let isUnfinished = sheet.hasPrefix("last look: ")
      answer = try await press(
        sheet.hasPrefix("folder") ? "Ask me each time" : isUnfinished ? "Save anyway…" : "Save…", in: room)
    }
    #expect(answer.contains("for saving"))
    answer = try await room.say("save", "Mine")
    #expect(!answer.contains("for saving"))
  }

  /// Finds words on the sharp picture and presses there, which nobody in the room can do.
  private func press(_ words: String, in room: OpenRoom) async throws -> String {
    try await Task.sleep(for: .milliseconds(200))
    try await room.say("look")
    guard let place = try await Eye.find(words, in: room.sharp()) else { return "" }
    return try await room.say("tap", "\(Int(place.x))", "\(Int(place.y))")
  }

  // MARK: Everything that can be done

  @Test("The Mac begins with a desktop and the app closed")
  func desktop() async throws {
    let room = try await OpenRoom()
    defer { room.close() }
    #expect(try await room.say("look").contains("001.png"))
    #expect(try await room.say("menus").contains("Finder"))
    #expect(try room.last("app") == nil)
    // The app is in the Dock.
    try await room.say("tap", "689", "860")
    #expect(try room.last("hit") as? String == "Dock: margin.")
    #expect(try room.last("app") as? String == "opened")
    #expect(try await room.say("menus").hasPrefix("Picture"))
    #expect(try await room.say("menus").contains("margin.   File   Edit"))
    try await room.say("desktop")
    #expect(try await room.say("menus").contains("Finder"))
    try await room.say("open", "margin.")
    #expect(try await room.say("menus").contains("margin."))
    // Files go into the empty window as into any other place of the Mac.
    try await room.say("drop", "New patient.pdf", "480", "400")
    #expect(try room.last("windows") as? [String] == ["New patient"])
    // What the app says about it is written down as well.
    try await room.say("drop", "Note.txt", "640", "400")
    #expect((try room.last("message") as? String)?.contains("“Note”") == true)
    // A text only opens to be read.
    try await room.say("open", "Note.txt")
    #expect(try room.last("viewer") as? String == "Note.txt")
    let read = try await room.say("read", "500", "120")
    #expect(read.contains("-read.png"))
    #expect((try room.last("words") as? String)?.contains("second page") == true)
    try await room.say("key", "cmd+w")
    #expect(try room.last("viewer") as? String == "closed")
    // From the desktop with the hand, and from there onto the icon of the app.
    try await room.say("desktop")
    let place = try #require(try await Eye.find("Rental", in: room.sharp()))
    try await room.say("drag", "\(Int(place.x))", "\(Int(place.y) - 30)", "689", "860")
    #expect(try room.last("windows") as? [String] == ["New patient", "Rental agreement"])
    #expect(try await room.say("open", "Nowhere.pdf").contains("There is no file with that name."))
    #expect(try await room.say("dance").contains("You can:"))
  }

  @Test("A hand marks, takes back, scrolls and rests")
  func hand() async throws {
    let room = try await OpenRoom()
    defer { room.close() }
    try await room.say("open", "Rental agreement.pdf")
    try await room.say("key", "d")
    #expect(try room.last("tool") as? String == "draw")
    try await room.say("drag", "500", "400", "700", "480", "so")
    #expect((try room.last("document") as? [String])?.first?.contains("added a line by hand") == true)
    #expect(try room.last("said") as? String == "so")
    try await room.say("key", "cmd+z")
    #expect((try room.last("document") as? [String])?.contains { $0.hasPrefix("gone: a line by hand") } == true)
    #expect(try await room.say("scroll", "down", "far").contains("What went by"))
    #expect(try await room.say("scroll", "up", "little").contains("What went by") == false)
    let label = try await room.say("hover", "237", "105")
    #expect(label.contains("a little label appears: “Sign (S)”"))
    #expect(try room.last("hit") as? String == "button: Sign")
    try await room.say("doubletap", "640", "300")
    try await room.say("wait", "1")
    #expect(try await room.say("listen", "237", "118").contains("doesn’t read aloud"))
    try await room.say("key", "Escape")
    #expect(try await room.say("key", "Nonsense").contains("There is no such key."))
    let menu = try await room.say("rightclick", "640", "400")
    #expect(menu.contains("A small menu is open:"))
    // Nothing else goes on as long as it is.
    #expect(try await room.say("type", "a").contains("Nothing else answers"))
    try await room.say("key", "Escape")
    #expect(try room.last("open") == nil)
  }

  @Test("Menus say what is in them and what is grey")
  func menus() async throws {
    let room = try await OpenRoom()
    defer { room.close() }
    try await room.say("open", "margin.")
    let file = try await room.say("menu", "File")
    #expect(file.contains("Open…    ⌘O"))
    #expect(file.contains("Save a Copy…    ⌘S    (grey)"))
    #expect(try await room.say("choose", "Save a Copy…").contains("is grey"))
    // One menu in another.
    #expect(try await room.say("choose", "Open Recent").contains("No Recent Documents"))
    try await room.say("cancel")
    let panel = try await room.say("choose", "File > Open…")
    #expect(panel.contains("A window of the Mac opens for choosing files."))
    #expect(panel.contains("Note.txt    (grey)"))
    #expect(try await room.say("pick", "Note.txt").contains("can’t be picked"))
    try await room.say("pick", "New patient.pdf", "Rental agreement", "both of them")
    #expect(Set(try room.last("windows") as? [String] ?? []) == ["New patient", "Rental agreement"])
    #expect(try room.last("said") as? String == "both of them")
    // The size of the page has a menu of its own, which the app opens itself and waits for.
    let place = try #require(try await Eye.find("%", in: room.sharp(), under: 70))
    let sizes = try await room.say("tap", "\(Int(place.x))", "\(Int(place.y))")
    #expect(sizes.contains("Actual size"))
    #expect(try await room.say("choose", "200%").contains("Picture"))
    #expect(try room.last("open") == nil)
    #expect(try await room.say("look").contains("Picture"))
  }

  @Test("The app waits for the answer to an alert, and goes on with it")
  func alerts() async throws {
    let room = try await OpenRoom()
    defer { room.close() }
    try await room.say("open", "Rental agreement.pdf")
    try await room.say("tap", "237", "105")
    #expect(try room.last("sheet") as? String == "signature pad")
    try await room.say("drag", "470", "480", "520", "380", "560", "470", "700", "430")
    #expect(try await room.say("key", "cmd+w").contains("Buttons: [Go back] [Close]"))
    #expect(try await room.say("tap", "400", "400").contains("Nothing else answers"))
    #expect(try await room.say("choose", "Go back").contains("Buttons") == false)
    #expect(try await room.say("key", "cmd+q").contains("Buttons: [Go back] [Quit]"))
    try await room.say("choose", "Quit")
    #expect(try room.last("app") as? String == "quit")
    #expect(try await room.say("menus").contains("Finder"))
  }

  @Test("A copy is saved, seen, saved again and sent")
  func copies() async throws {
    let room = try await OpenRoom()
    defer { room.close() }
    try await room.say("open", "New patient.pdf")
    // The app first has to find where somebody is meant to write, and says so when it has.
    try await room.see("left to fill")
    try await room.say("key", "Tab")
    try await room.say("type", "Nora Ellis")
    try await room.say("key", "Escape")
    try await save(in: room)
    #expect(try room.last("files") as? [String] == ["Mine.pdf"])
    // What was made is only shown.
    try await room.say("open", "Mine.pdf")
    #expect(try room.last("viewer") as? String == "Mine.pdf")
    try await room.say("key", "cmd+w")
    // The same name again.
    _ = try await room.say("choose", "File > Save a Copy…")
    _ = try await press("Save anyway…", in: room)
    let asks = try await room.say("save", "Mine")
    #expect(asks.contains("already exists"))
    #expect(try await room.say("choose", "Cancel").contains("for saving"))
    try await room.say("cancel")
    try await room.say("key", "Escape")
    _ = try await room.say("choose", "File > Send a Copy…")
    try await Task.sleep(for: .seconds(1))
    let ways = try await press("Send anyway…", in: room)
    #expect(ways.contains("A list opens at the button"))
    let mail = try await room.say("choose", "Mail")
    #expect(mail.contains("A new message in Mail is open"))
    #expect(try await room.say("send", "the clinic").contains("It is sent."))
    let end = try await room.say("leave", "done")
    #expect(end.contains("You shut the Mac"))
    #expect(!end.contains("?"))
    try await room.waitUntilClosed()
    let last = try #require(try room.log().last)
    #expect((last["reached"] as? [String])?.last == "sent")
    let copies = try #require(last["copies"] as? [[String: Any]])
    #expect(copies.count == 2)
    let text = try String(contentsOf: room.behind.appending(path: "copies/Mine.txt"), encoding: .utf8)
    #expect(text.contains("Nora Ellis"))
    #expect(FileManager.default.fileExists(atPath: room.behind.appending(path: "memory.txt").path))
  }

  @Test("Whoever runs out of patience goes")
  func patience() async throws {
    let room = try await OpenRoom(
      person: #"{"patience":4,"shaky":0,"interruptions":[{"at":2,"what":"The bell rings."}]}"#)
    defer { room.close() }
    var answer = ""
    for _ in 0..<12 where !answer.contains("You shut the Mac") { answer = try await room.say("tap", "300", "300") }
    #expect(answer.contains("You have had enough"))
    try await room.waitUntilClosed()
    #expect(try room.log().contains { $0["event"] as? String == "The bell rings." })
    #expect(try room.log().last?["end"] as? String == "has had enough")
  }

  // MARK: Several

  @Test("Two people at once have nothing of each other")
  func two() async throws {
    async let one = OpenRoom("ada")
    async let other = OpenRoom("ben")
    let (ada, ben) = try await (one, other)
    defer {
      ada.close()
      ben.close()
    }
    for room in [ada, ben] {
      try await room.say("open", "New patient.pdf")
      try await room.say("key", "cmd+f")
    }
    async let a = ada.say("type", "allergy")
    async let b = ben.say("type", "telephone")
    _ = try await (a, b)
    for room in [ada, ben] {
      try await room.say("key", "cmd+a")
      try await room.say("key", "cmd+x")
      try await room.say("key", "cmd+v")
    }
    #expect(try await Eye.find("allergy", in: ada.sharp(), under: 70) != nil)
    #expect(try await Eye.find("telephone", in: ben.sharp(), under: 70) != nil)
    try await save(in: ada)
    #expect(FileManager.default.fileExists(atPath: ada.behind.appending(path: "Mac/Desktop/Mine.pdf").path))
    #expect(!FileManager.default.fileExists(atPath: ben.behind.appending(path: "Mac/Desktop/Mine.pdf").path))
    #expect(try await ada.say("menu", "File").contains("Open Recent"))
  }
}
