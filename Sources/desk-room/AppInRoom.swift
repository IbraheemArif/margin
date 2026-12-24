import AppKit
import DeskKit
import MarginApp
import MarginUI

/// The app on the person's Mac: closed at first, then opened, used and perhaps quit, as often as they like. What it keeps
/// is there the next time, as on any Mac.
@MainActor
final class AppInRoom {
  private let place: StorePlace
  private let mac: OwnMac
  /// The part of the screen that windows have.
  private let ground: CGRect
  private(set) var delegate: AppDelegate?
  private var hands: [ObjectIdentifier: Hand] = [:]
  /// All windows that can be seen, from the back to the front.
  private(set) var windows: [NSWindow] = []
  private(set) var inDock: [NSWindow] = []
  private var places: [ObjectIdentifier: CGRect] = [:]
  /// The person's own, for all their windows.
  let clipboard = NSPasteboard.withUniqueName()
  var onPrint: (CheckedCopy, String) -> Void = { _, _ in }
  var onShare: (SharePicker) -> Void = { _ in }
  var onForward: () -> Void = {}

  init(on mac: OwnMac, ground: CGRect) {
    (self.mac, self.ground) = (mac, ground)
    // The key is only known here, so what is kept is gone with this process.
    place = StorePlace(in: mac.kept)
    clipboard.clearContents()
    Settled.store = SettingsInMemory(suiteName: "desk-room") ?? .standard
    FinishedPDFs.documents = mac.documents
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
      let window = note.object as? NSWindow
      MainActor.assumeIsolated { [weak self] in if let window { self?.isGone(window) } }
    }
  }

  var isOpen: Bool { delegate != nil }
  var front: NSWindow? { windows.last }
  func isFront(_ window: NSWindow) -> Bool { window === front }
  var controllers: [DocumentWindowController] { delegate?.windows.all ?? [] }
  /// Of the document in front, also under a panel or the settings.
  var controller: DocumentWindowController? {
    windows.lazy.reversed().compactMap { $0.windowController as? DocumentWindowController }.first
  }

  // MARK: Opening and quitting

  /// As macOS does it: files from the desktop are handed over before the app has finished launching.
  func launch(opening files: [URL] = []) {
    if let delegate {
      if !files.isEmpty { delegate.application(NSApplication.shared, open: files) }
      if files.isEmpty, windows.isEmpty {
        if let window = inDock.last {
          window.makeKeyAndOrderFront(nil)
        } else {
          _ = delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false)
        }
      }
      return onForward()
    }
    let keeper = Keeper(at: place.folder, keys: place.keys, options: place.options)
    let new = AppDelegate(
      engines: .real(keeper, practice: PracticeForm(in: mac.kept.appending(path: "Practice"))))
    delegate = new
    new.windows.onMake = { [weak self] in self?.prepare($0) }
    NSApplication.shared.mainMenu = MainMenu.make(for: new)
    let started = Notification(name: NSApplication.didFinishLaunchingNotification, object: NSApplication.shared)
    new.applicationWillFinishLaunching(started)
    if !files.isEmpty { new.application(NSApplication.shared, open: files) }
    new.applicationDidFinishLaunching(started)
    onForward()
  }

  private func prepare(_ controller: DocumentWindowController) {
    controller.clipboard = clipboard
    controller.voice = QuietVoice()
    controller.onPrint = { [weak self, weak controller] in self?.onPrint($0, controller?.window?.title ?? "") }
    controller.onShare = { [weak self] picker, _ in self?.onShare(picker) }
    if let window = controller.window { window.setContentSize(usualSize(of: window)) }
  }

  private func usualSize(of window: NSWindow) -> CGSize {
    guard window is DocumentWindow else { return window.frame.size }
    return CGSize(
      width: min(Measure.openingWindow.width, ground.width), height: min(Measure.openingWindow.height, ground.height))
  }

  func quit() {
    guard let delegate else { return }
    Task {
      guard await delegate.prepareToQuit() else { return }
      for controller in delegate.windows.all { controller.window?.close() }
      for window in windows + inDock { window.close() }
      await delegate.windows.recentsAreUpToDate()
      if self.delegate === delegate { self.delegate = nil }
      NSApplication.shared.mainMenu = nil
    }
  }

  func close() { clipboard.releaseGlobally() }

  // MARK: Windows

  /// It is put in front of the others, and stays out of sight of whoever owns this Mac.
  func comesForward(_ window: NSWindow) {
    // The Mac has little ones of its own, such as the one for the place where somebody types.
    guard window.styleMask.contains(.titled) || window is PanelWindow else { return window.orderBack(nil) }
    if places[ObjectIdentifier(window)] == nil {
      Hand.putOutOfSight(window, size: usualSize(of: window))
      put(window)
    }
    window.animationBehavior = .none
    let before = front
    windows.removeAll { $0 === window }
    inDock.removeAll { $0 === window }
    windows.append(window)
    // The app asks the Mac which of its windows is in front.
    for window in windows.reversed() { window.orderBack(nil) }
    if before !== window {
      before?.resignKey()
      window.becomeKey()
    }
    onForward()
  }

  private func put(_ window: NSWindow) {
    let size = window.frame.size
    let top = window is DocumentWindow ? ground.minY : max(ground.midY - size.height / 2 - 30, ground.minY)
    places[ObjectIdentifier(window)] = CGRect(
      origin: CGPoint(x: (ground.midX - size.width / 2).rounded(), y: top.rounded()), size: size)
  }

  /// Where it is on the person's screen, from the top left.
  func frame(of window: NSWindow) -> CGRect { places[ObjectIdentifier(window)] ?? .zero }

  private func isGone(_ window: NSWindow) {
    let wasFront = isFront(window)
    windows.removeAll { $0 === window }
    inDock.removeAll { $0 === window }
    (places[ObjectIdentifier(window)], hands[ObjectIdentifier(window)]) = (nil, nil)
    if wasFront { front?.becomeKey() }
  }

  func goesToDock(_ window: NSWindow) {
    windows.removeAll { $0 === window }
    inDock.append(window)
    front?.becomeKey()
  }

  /// Between as large as it can be and as it was.
  func changesSize(_ window: NSWindow) {
    guard window is DocumentWindow else { return }
    let isLarge = window.frame.size == ground.size
    Hand.putOutOfSight(window, size: isLarge ? usualSize(of: window) : ground.size)
    put(window)
  }

  /// Whether all windows with documents lie exactly over each other.
  var hidesOthers: Bool {
    Set(windows.filter { $0.windowController is DocumentWindowController }.map { NSStringFromRect(frame(of: $0)) })
      .count == 1
  }

  /// The one at a place on the screen, with that place in it.
  func window(at place: CGPoint) -> (window: NSWindow, point: CGPoint)? {
    windows.last { frame(of: $0).contains(place) }.map {
      ($0, CGPoint(x: place.x - frame(of: $0).minX, y: place.y - frame(of: $0).minY))
    }
  }

  // MARK: The hand

  /// Works a window of the app, whichever it is.
  func hand(at window: NSWindow) -> Hand? {
    if let hand = hands[ObjectIdentifier(window)] { return hand }
    let own = window.windowController as? DocumentWindowController
    guard let controller = own ?? controllers.last ?? delegate?.windows.make() else { return nil }
    let (print, share, clipboard, voice) = (
      controller.onPrint, controller.onShare, controller.clipboard, controller.voice
    )
    let hand = Hand(controller, size: controller.window?.frame.size ?? .zero, keepsSettings: true)
    (controller.onPrint, controller.onShare, controller.clipboard, controller.voice) = (print, share, clipboard, voice)
    if own == nil { hand.over = window }
    hand.onMenuKey = { NSApplication.shared.mainMenu?.performKeyEquivalent(with: $0) ?? false }
    hands[ObjectIdentifier(window)] = hand
    // It has put the window behind the others.
    for window in windows.reversed() { window.orderBack(nil) }
    return hand
  }

  /// A picture of a window as it is now, twice as large as it is.
  func picture(of window: NSWindow) throws -> CGImage {
    Snapshot.framed(try Snapshot().picture(of: window), window)
  }
}
