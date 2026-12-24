import AppKit
import DeskKit
import MarginApp

/// What macOS would do on the screen, taken over: nothing of it opens, and the room is told instead.
///
/// The app isn't asked to behave in another way. It opens a menu, an alert or a panel as always, and waits for the answer
/// as always. Only the Mac under it is another one.
@MainActor
enum PlainMac {
  private weak static var room: Room?
  /// What was chosen in a panel, for the app to ask.
  static var chosen: [ObjectIdentifier: [URL]] = [:]

  static func takeOver(for room: Room) {
    self.room = room
    takeWindows()
    takeMenus()
    takePanels()
    takeRest()
  }

  // MARK: Windows

  private static func takeWindows() {
    // Whatever is ever put on the screen can't be seen there.
    typealias SetAlpha = @convention(c) (NSWindow, Selector, CGFloat) -> Void
    let alpha = #selector(setter: NSWindow.alphaValue)
    if let method = class_getInstanceMethod(NSWindow.self, alpha) {
      let real = unsafeBitCast(method_getImplementation(method), to: SetAlpha.self)
      let none: @convention(block) (NSWindow, CGFloat) -> Void = { window, _ in real(window, alpha, 0) }
      method_setImplementation(method, imp_implementationWithBlock(none))
    }
    typealias Order = @convention(c) (NSWindow, Selector, Int, Int) -> Void
    let order = #selector(NSWindow.order(_:relativeTo:))
    if let method = class_getInstanceMethod(NSWindow.self, order) {
      let real = unsafeBitCast(method_getImplementation(method), to: Order.self)
      let hidden: @convention(block) (NSWindow, Int, Int) -> Void = { window, place, other in
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        real(window, order, place, other)
      }
      method_setImplementation(method, imp_implementationWithBlock(hidden))
    }
    let forward: @convention(block) (NSWindow, AnyObject?) -> Void = { window, _ in room?.app.comesForward(window) }
    replace(NSWindow.self, "makeKeyAndOrderFront:", forward)
    replace(NSWindow.self, "orderFront:", forward)
    let regardless: @convention(block) (NSWindow) -> Void = { room?.app.comesForward($0) }
    replace(NSWindow.self, "orderFrontRegardless", regardless)
    let isFront: @convention(block) (NSWindow) -> Bool = { room?.app.isFront($0) ?? false }
    replace(NSWindow.self, "isKeyWindow", isFront)
    replace(NSWindow.self, "isMainWindow", isFront)
    let front: @convention(block) (NSApplication) -> NSWindow? = { _ in room?.app.front }
    replace(NSApplication.self, "keyWindow", front)
    replace(NSApplication.self, "mainWindow", front)
    let yes: @convention(block) (NSApplication) -> Bool = { _ in true }
    replace(NSApplication.self, "isActive", yes)
    let away: @convention(block) (NSWindow, AnyObject?) -> Void = { window, _ in room?.app.goesToDock(window) }
    replace(NSWindow.self, "miniaturize:", away)
    replace(NSWindow.self, "performMiniaturize:", away)
    let stays: @convention(block) (NSWindow, AnyObject?) -> Void = { _, _ in }
    replace(NSWindow.self, "performWindowDragWithEvent:", stays)
    let grows: @convention(block) (NSWindow, AnyObject?) -> Void = { window, _ in room?.app.changesSize(window) }
    for name in ["zoom:", "performZoom:", "toggleFullScreen:"] { replace(NSWindow.self, name, grows) }
    let hides: @convention(block) (NSApplication, AnyObject?) -> Void = { _, _ in room?.goToDesktop() }
    replace(NSApplication.self, "hide:", hides)
    let quits: @convention(block) (NSApplication, AnyObject?) -> Void = { _, _ in room?.app.quit() }
    replace(NSApplication.self, "terminate:", quits)
  }

  // MARK: Menus

  /// All ways to open one end in one of these. Each is a call that returns when the menu is gone.
  private static func takeMenus() {
    let own: @convention(block) (NSMenu) -> Bool = { open($0) }
    for name in [
      "popUpMenuPositioningItem:atLocation:inView:", "popUpMenuPositioningItem:atLocation:inView:appearance:",
      "_popUpMenuRelativeToRect:inView:preferredEdge:", "_popUpMenuWithEvent:forView:",
    ] { replace(NSMenu.self, name, own) }
    let given: @convention(block) (AnyObject, NSMenu?) -> Bool = { _, menu in menu.map(open) ?? false }
    for name in ["popUpContextMenu:withEvent:forView:", "popUpContextMenu:withEvent:forView:withFont:"] {
      replace(object_getClass(NSMenu.self), name, given)
    }
    for kind in ["NSCocoaMenuImpl", "NSCarbonMenuImpl", "NSContextMenuImpl"] {
      let kind: AnyClass? = NSClassFromString(kind)
      for name in [
        "popUpMenu:atLocation:width:forView:withSelectedItem:withFont:",
        "popUpMenu:atLocation:width:forView:withSelectedItem:withFont:withFlags:withOptions:",
        "popUpMenu:atLocation:width:view:selectedItemIndexProvider:font:flags:options:",
        "popUpMenu:atLocation:width:view:selectedItemIndexProvider:font:positioningRect:flags:options:",
        "_popUpContextMenu:withEvent:forView:", "_popUpContextMenu:withEvent:forView:withFont:",
      ] { replace(kind, name, given) }
    }
  }

  private static func open(_ menu: NSMenu) -> Bool {
    guard let room else { return false }
    var item: NSMenuItem?
    room.waits(for: .menu(menu) { item = $0 })
    guard let item, let menu = item.menu else { return false }
    menu.performActionForItem(at: menu.index(of: item))
    return true
  }

  // MARK: Alerts and panels

  private static func takePanels() {
    let alert: @convention(block) (NSAlert) -> Int = { alert in
      guard let room else { return NSApplication.ModalResponse.alertFirstButtonReturn.rawValue }
      var answer = 0
      room.waits(for: .alert(alert) { answer = $0 })
      return NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + answer
    }
    replace(NSAlert.self, "runModal", alert)
    typealias Done = @convention(block) (Int) -> Void
    let sheet: @convention(block) (NSAlert, NSWindow, Done?) -> Void = { alert, _, done in
      let first = NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
      room?.asks(.alert(alert) { done?(first + $0) })
    }
    replace(NSAlert.self, "beginSheetModalForWindow:completionHandler:", sheet)
    let panel: @convention(block) (NSSavePanel, NSWindow, Done?) -> Void = { panel, _, done in
      guard let room else { return }
      room.asks(.panel(panel, on: room.mac) { done?($0) })
    }
    replace(NSSavePanel.self, "beginSheetModalForWindow:completionHandler:", panel)
    let url: @convention(block) (NSSavePanel) -> NSURL? = { chosen[ObjectIdentifier($0)]?.first as NSURL? }
    replace(NSSavePanel.self, "URL", url)
    let urls: @convention(block) (NSOpenPanel) -> NSArray = { (chosen[ObjectIdentifier($0)] ?? []) as NSArray }
    replace(NSOpenPanel.self, "URLs", urls)
  }

  // MARK: The rest

  private static func takeRest() {
    let board: @convention(block) (AnyObject) -> NSPasteboard? = { _ in room?.app.clipboard }
    replace(object_getClass(NSPasteboard.self), "generalPasteboard", board)
    let shows: @convention(block) (NSWorkspace, NSArray) -> Void = { _, files in
      if let file = files.firstObject as? URL { room?.showsInFinder(file) }
    }
    replace(NSWorkspace.self, "activateFileViewerSelectingURLs:", shows)
    let opens: @convention(block) (NSWorkspace, NSURL) -> Bool = { _, address in
      room?.news.append("The web browser opens, and begins to load \(address.absoluteString ?? "a page").")
      return true
    }
    replace(NSWorkspace.self, "openURL:", opens)
  }

  private static func replace(_ kind: AnyClass?, _ name: String, _ block: Any) {
    guard let kind, let method = class_getInstanceMethod(kind, Selector((name))) else { return }
    let new = imp_implementationWithBlock(block)
    // One that it has from another class stays as it is there.
    if !class_addMethod(kind, Selector((name)), new, method_getTypeEncoding(method)) {
      method_setImplementation(method, new)
    }
  }
}
