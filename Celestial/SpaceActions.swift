import AppKit
import ApplicationServices
import Darwin
import os

/// Adds a desktop and closes one.
///
/// Close calls `CGSSpaceDestroy` from this process. When the desktop is still
/// there afterward, the fallback opens Mission Control and uses its remove
/// action. New Space has no matching call. It opens Mission Control and presses
/// Add Desktop, which on macOS 27 lives in WindowManager rather than the Dock.
enum SpaceActions {
  private static let log = Logger(subsystem: "com.williamentriken.celeste", category: "space")

  static func addDesktop(onDisplayUUID uuid: String) {
    let snapshot = SpaceMonitor.snapshot()
    guard canAddDesktop(desktopCount: userDesktopCount(on: uuid, snapshot: snapshot)) else {
      log.error("This display already has \(maximumUserDesktops) desktops")
      return
    }
    guard
      let screen = snapshot.screens.first(where: {
        $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame
      })
    else {
      log.error("No display for a new Space")
      return
    }
    guard AXIsProcessTrusted() else {
      _ = SpaceSwitch.promptForControl()
      return
    }
    MissionControl.perform(on: screen.displayID) { display in
      guard let button = MissionControl.element(withIdentifier: "mc.spaces.add", under: display) else {
        log.error("Mission Control has no Add Desktop button")
        return
      }
      guard MissionControl.performAction("AXPress", on: button) else {
        log.error("Add Desktop was refused")
        return
      }
    }
  }

  static func closeDesktop(uuid: String) {
    let snapshot = SpaceMonitor.snapshot()
    guard let found = spaceOnDisplay(uuid: uuid, snapshot: snapshot),
      canCloseSpace(found.space, on: found.display)
    else { return }
    guard confirmClose() else { return }
    if found.space.id64 > 0 {
      _ = SkyLightSpaces.destroySpace(id: UInt64(found.space.id64))
    }
    watchUntilGone(uuid: uuid, attempts: 4) {
      guard AXIsProcessTrusted() else {
        _ = SpaceSwitch.promptForControl()
        return
      }
      let current = SpaceMonitor.snapshot()
      guard
        let still = spaceOnDisplay(uuid: uuid, snapshot: current),
        let index = still.display.spaces.firstIndex(where: {
          $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame
        }),
        let displayID = current.screens.first(where: {
          $0.uuid.caseInsensitiveCompare(displayUUID(for: still.display, snapshot: current))
            == .orderedSame
        })?.displayID
      else { return }
      MissionControl.perform(on: displayID) { display in
        guard
          let list = MissionControl.element(withIdentifier: "mc.spaces.list", under: display)
        else {
          log.error("Mission Control has no desktop list")
          return
        }
        let spaces = MissionControl.children(of: list)
        guard spaces.indices.contains(index) else { return }
        guard MissionControl.performAction("AXRemoveDesktop", on: spaces[index]) else {
          log.error("Close was refused")
          return
        }
      }
    }
  }

  private static func confirmClose() -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Close this Space?"
    alert.informativeText = "Windows on it move to another Space."
    let close = alert.addButton(withTitle: "Close")
    close.hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    NSApp.activate()
    return alert.runModal() == .alertFirstButtonReturn
  }

  private static func displayUUID(for display: ParsedDisplay, snapshot: SpaceSnapshot) -> String {
    let refs = snapshot.screens.map { (uuid: $0.uuid, isPrimary: $0.isPrimary) }
    guard
      let index = screenIndex(forDisplayIdentifier: display.identifier, screens: refs),
      snapshot.screens.indices.contains(index)
    else { return display.identifier }
    return snapshot.screens[index].uuid
  }

  private static func watchUntilGone(uuid: String, attempts: Int, otherwise: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
      if spaceOnDisplay(uuid: uuid, snapshot: SpaceMonitor.snapshot()) == nil { return }
      if attempts <= 1 {
        otherwise()
        return
      }
      watchUntilGone(uuid: uuid, attempts: attempts - 1, otherwise: otherwise)
    }
  }
}

/// The Mission Control accessibility tree. On macOS 27 the desktop buttons
/// belong to WindowManager. Earlier systems keep them under the Dock.
private enum MissionControl {
  private static let applicationServices: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices",
    RTLD_LAZY
  )

  static func perform(on displayID: CGDirectDisplayID, action: @escaping (AXUIElement) -> Void) {
    let alreadyOpen = !displays().isEmpty
    if !alreadyOpen { toggle() }
    waitForDisplays(attempts: 20) {
      let ready = displays()
      if let display = match(displayID, in: ready) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
          if let settled = match(displayID, in: displays()) {
            action(settled)
          } else {
            action(display)
          }
          // The press is synchronous. Mission Control still needs a moment
          // to apply it before the toggle that closes the view.
          guard !alreadyOpen else { return }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            toggle()
          }
        }
      } else if !alreadyOpen {
        toggle()
      }
    }
  }

  private static func toggle() {
    guard let applicationServices,
      let symbol = dlsym(applicationServices, "CoreDockSendNotification")
    else { return }
    typealias Notify = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void
    let notify = unsafeBitCast(symbol, to: Notify.self)
    notify("com.apple.expose.awake" as CFString, nil)
  }

  private static func waitForDisplays(attempts: Int, then: @escaping () -> Void) {
    if !displays().isEmpty || attempts <= 0 {
      then()
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      waitForDisplays(attempts: attempts - 1, then: then)
    }
  }

  private static func displays() -> [AXUIElement] {
    var found: [AXUIElement] = []
    if let dock = applicationElement("com.apple.dock") {
      for root in elements(withIdentifier: "mc", under: dock, depth: 3) {
        found.append(contentsOf: elements(withIdentifier: "mc.display", under: root, depth: 3))
      }
    }
    if let manager = applicationElement("com.apple.WindowManager") {
      found.append(contentsOf: elements(withIdentifier: "mc.display", under: manager, depth: 3))
    }
    return found.filter {
      element(withIdentifier: "mc.spaces", under: $0) != nil
    }
  }

  private static func match(_ displayID: CGDirectDisplayID, in displays: [AXUIElement]) -> AXUIElement? {
    if let matched = displays.first(where: { attributeUInt32($0, "AXDisplayID") == displayID }) {
      return matched
    }
    return displays.count == 1 ? displays[0] : nil
  }

  static func element(withIdentifier identifier: String, under root: AXUIElement) -> AXUIElement? {
    elements(withIdentifier: identifier, under: root, depth: 4).first
  }

  static func children(of element: AXUIElement) -> [AXUIElement] {
    guard let value = attribute(element, kAXChildrenAttribute as String) else { return [] }
    let object = value as AnyObject
    guard CFGetTypeID(object) == CFArrayGetTypeID() else { return [] }
    let array = object as! CFArray
    var children: [AXUIElement] = []
    for index in 0..<CFArrayGetCount(array) {
      guard let raw = CFArrayGetValueAtIndex(array, index) else { continue }
      children.append(Unmanaged<AXUIElement>.fromOpaque(raw).takeUnretainedValue())
    }
    return children
  }

  static func performAction(_ name: String, on element: AXUIElement) -> Bool {
    AXUIElementPerformAction(element, name as CFString) == .success
  }

  private static func applicationElement(_ bundleID: String) -> AXUIElement? {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    else { return nil }
    return AXUIElementCreateApplication(app.processIdentifier)
  }

  private static func elements(withIdentifier identifier: String, under root: AXUIElement, depth: Int)
    -> [AXUIElement]
  {
    var found: [AXUIElement] = []
    func walk(_ element: AXUIElement, _ remaining: Int) {
      guard remaining >= 0 else { return }
      if attributeString(element, kAXIdentifierAttribute as String) == identifier {
        found.append(element)
      }
      guard remaining > 0 else { return }
      for child in children(of: element) {
        walk(child, remaining - 1)
      }
    }
    walk(root, depth)
    return found
  }

  private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
      return nil
    }
    return value
  }

  private static func attributeString(_ element: AXUIElement, _ name: String) -> String? {
    attribute(element, name) as? String
  }

  private static func attributeUInt32(_ element: AXUIElement, _ name: String) -> UInt32? {
    guard let number = attribute(element, name) as? NSNumber else { return nil }
    return number.uint32Value
  }
}
