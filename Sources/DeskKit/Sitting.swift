import CryptoKit
import Foundation
import MarginApp
import MarginUI
import PrivateStore

/// A store in a folder of its own, with a key that only this process knows. It is never the real one.
public struct StorePlace: Sendable {
  public let folder: URL
  package var keys: any KeyKeeper
  package var options = PrivateStore.Options()

  public init(in folder: URL) { self.init(in: folder, keys: KeyInMemory()) }

  /// Makes every attempt to save fail while `isFull` says so, as on a disk without room.
  public mutating func makeFull(when isFull: @escaping @Sendable () -> Bool) {
    options.step = { _, _ in if isFull() { throw StoreProblem.diskFull } }
  }

  /// - Parameter key: Any text. Two processes with the same one can open the same store.
  public init(in folder: URL, key: String) {
    self.init(in: folder, keys: KeyInMemory(Data(SHA256.hash(data: Data(key.utf8)))))
  }

  package init(in folder: URL, keys: any KeyKeeper) {
    self.folder = folder.appending(path: "Private")
    self.keys = keys
  }
}

/// The app from when it is opened until it quits, with everything it is made of. A second one in the
/// same place knows only what the first one kept.
@MainActor
public final class Sitting {
  public let app: AppDelegate
  public let hand: Hand
  public var windows: Windows { app.windows }
  public var keeper: Keeper { app.engines.keeper }

  /// - Parameter readsForms: Finds the blanks of any page, as the app does. Otherwise only those of the samples are known.
  public init(at place: StorePlace, size: CGSize = Hand.usualSize, readsForms: Bool = false) {
    let keeper = Keeper(at: place.folder, keys: place.keys, options: place.options)
    var engines = readsForms ? Engines.real(keeper) : .standIns(keeper)
    // Beside the store, as in the app.
    engines.practice = PracticeForm(in: place.folder.deletingLastPathComponent().appending(path: "Practice"))
    app = AppDelegate(engines: engines)
    let windows = app.windows
    windows.onMake = { if let window = $0.window { Hand.putOutOfSight(window, size: size) } }
    app.engines.keeper.start()
    hand = Hand(windows, size: size)
    var isReady = false
    Task {
      await keeper.isReady()
      await windows.recentsAreUpToDate()
      isReady = true
    }
    hand.wait { isReady }
  }

  /// Another window of the same app.
  public func window() -> Hand { Hand(windows) }

  /// Returns false if it didn't quit, because the person went back.
  @discardableResult
  public func quit() -> Bool {
    var answer: Bool?
    Task { answer = await app.prepareToQuit() }
    hand.wait(20) { answer != nil }
    guard answer == true else { return false }
    for controller in windows.all { controller.window?.close() }
    // In the real app the process is gone by now. Here nothing may go on behind the back of the next one.
    var isOver = false
    Task {
      await windows.recentsAreUpToDate()
      isOver = true
    }
    return hand.wait { isOver }
  }
}
