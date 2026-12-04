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
      guard let button = MissionControl.element(withIdentifier: "mc.spaces.add", under: display)
      else {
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
    guard closeDecision(uuid: uuid, snapshot: SpaceMonitor.snapshot()) != .stop else { return }
    guard confirmClose() else { return }
    // The alert can stay open while the other desktop goes away. The id from
    // before the alert would then destroy the last desktop.
    switch closeDecision(uuid: uuid, snapshot: SpaceMonitor.snapshot()) {
    case .stop:
      return
    case .accessibilityOnly:
      break
    case .destroy(let id):
      _ = SkyLightSpaces.destroySpace(id: id)
    }
    watchUntilGone(uuid: uuid, attempts: 4) {
      guard AXIsProcessTrusted() else {
        _ = SpaceSwitch.promptForControl()
        return
      }
      let current = SpaceMonitor.snapshot()
      guard
        let still = spaceOnDisplay(uuid: uuid, snapshot: current),
        canCloseSpace(still.space, on: still.display),
        let displayID = current.screens.first(where: {
          $0.uuid.caseInsensitiveCompare(displayUUID(for: still.display, snapshot: current))
            == .orderedSame
        })?.displayID
      else { return }
      MissionControl.perform(on: displayID) { display in
        let settled = SpaceMonitor.snapshot()
        guard
          let live = spaceOnDisplay(uuid: uuid, snapshot: settled),
          canCloseSpace(live.space, on: live.display),
          let list = MissionControl.element(withIdentifier: "mc.spaces.list", under: display)
        else {
          log.error("Close could not match that Space")
          return
        }
        let spaces = MissionControl.children(of: list)
        guard
          let index = removableDesktopIndex(
            uuid: uuid,
            spaceUUIDs: live.display.spaces.map(\.uuid),
            axIdentifiers: spaces.map { MissionControl.identifier(of: $0) }
          ),
          spaces.indices.contains(index),
          MissionControl.performAction("AXRemoveDesktop", on: spaces[index])
        else {
          log.error("Close could not match that Space")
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

  private static var gate = SerialGate()
  private static var jobs: [(@escaping () -> Void) -> Void] = []

  static func perform(on displayID: CGDirectDisplayID, action: @escaping (AXUIElement) -> Void) {
    jobs.append { done in
      run(on: displayID, action: action, done: done)
    }
    guard gate.enter() else { return }
    start()
  }

  private static func start() {
    guard !jobs.isEmpty else { return }
    let job = jobs.removeFirst()
    job {
      guard gate.leave() else { return }
      start()
    }
  }

  /// One open, press, and cleanup. The next request waits until `done`, so
  /// its cleanup toggle cannot dismiss Mission Control during this delay.
  private static func run(
    on displayID: CGDirectDisplayID,
    action: @escaping (AXUIElement) -> Void,
    done: @escaping () -> Void
  ) {
    let alreadyOpen = !displays().isEmpty
    if !alreadyOpen { toggle() }
    waitForDisplay(displayID, attempts: 20) { matched in
      guard matched != nil else {
        closeIfWeOpenedIt(openedByUs: !alreadyOpen)
        done()
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        guard let settled = match(displayID, in: displays()) else {
          closeIfWeOpenedIt(openedByUs: !alreadyOpen)
          done()
          return
        }
        action(settled)
        // The press is synchronous. Mission Control still needs a moment
        // to apply it before the toggle that closes the view.
        guard !alreadyOpen else {
          done()
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
          closeIfWeOpenedIt(openedByUs: true)
          done()
        }
      }
    }
  }

  /// `com.apple.expose.awake` toggles. A cleanup toggle while the view is
  /// already dismissed opens it again.
  private static func closeIfWeOpenedIt(openedByUs: Bool) {
    guard shouldCloseMissionControl(openedByUs: openedByUs, stillOpen: !displays().isEmpty) else {
      return
    }
    toggle()
  }

  private static func toggle() {
    guard let applicationServices,
      let symbol = dlsym(applicationServices, "CoreDockSendNotification")
    else { return }
    typealias Notify = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void
    let notify = unsafeBitCast(symbol, to: Notify.self)
    notify("com.apple.expose.awake" as CFString, nil)
  }

  private static func waitForDisplay(
    _ displayID: CGDirectDisplayID, attempts: Int, then: @escaping (AXUIElement?) -> Void
  ) {
    if let matched = match(displayID, in: displays()) {
      then(matched)
      return
    }
    if attempts <= 0 {
      then(nil)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      waitForDisplay(displayID, attempts: attempts - 1, then: then)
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

  private static func match(_ displayID: CGDirectDisplayID, in displays: [AXUIElement])
    -> AXUIElement?
  {
    let axIDs = displays.map { attributeUInt32($0, "AXDisplayID") }
    let attached = SpaceMonitor.attachedScreens().map(\.displayID)
    guard
      let index = missionControlDisplayIndex(
        requestedID: displayID, axDisplayIDs: axIDs, attachedIDs: attached),
      displays.indices.contains(index)
    else { return nil }
    return displays[index]
  }

  static func identifier(of element: AXUIElement) -> String? {
    attributeString(element, kAXIdentifierAttribute as String)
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

  private static func elements(
    withIdentifier identifier: String, under root: AXUIElement, depth: Int
  )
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

/// Mission Control requests run one at a time. `enter` starts the first.
/// A later `enter` waits. `leave` starts the next waiter, or goes idle.
struct SerialGate {
  private var running = false
  private var waiting = 0

  mutating func enter() -> Bool {
    if running {
      waiting += 1
      return false
    }
    running = true
    return true
  }

  mutating func leave() -> Bool {
    if waiting > 0 {
      waiting -= 1
      return true
    }
    running = false
    return false
  }
}

enum CloseDecision: Equatable {
  case stop
  case accessibilityOnly
  case destroy(UInt64)
}

/// Whether Close may remove this Space in the snapshot taken after the alert.
/// A last desktop and a full-screen Space stop. A desktop with no `id64` uses
/// the Mission Control action only.
func closeDecision(uuid: String, snapshot: SpaceSnapshot) -> CloseDecision {
  guard let found = spaceOnDisplay(uuid: uuid, snapshot: snapshot),
    canCloseSpace(found.space, on: found.display)
  else { return .stop }
  guard found.space.id64 > 0 else { return .accessibilityOnly }
  return .destroy(UInt64(found.space.id64))
}

/// A cleanup toggle runs only when this request opened Mission Control and the
/// user has not dismissed it.
func shouldCloseMissionControl(openedByUs: Bool, stillOpen: Bool) -> Bool {
  openedByUs && stillOpen
}

/// The accessibility child to remove. An identifier that names the Space wins.
/// Otherwise the index is used only when the two lists are the same length.
/// A shorter or longer accessibility list is a different row, so the call stops.
func removableDesktopIndex(uuid: String, spaceUUIDs: [String], axIdentifiers: [String?]) -> Int? {
  if let named = axIdentifiers.firstIndex(where: {
    $0?.caseInsensitiveCompare(uuid) == .orderedSame
  }) {
    return named
  }
  guard axIdentifiers.count == spaceUUIDs.count else { return nil }
  return spaceUUIDs.firstIndex { $0.caseInsensitiveCompare(uuid) == .orderedSame }
}

/// Which Mission Control display matches the screen Celeste asked for.
/// An element whose `AXDisplayID` differs is never a stand-in. An element with
/// no id is used only when it is the only one and the only attached screen is
/// the one that was requested.
func missionControlDisplayIndex(
  requestedID: CGDirectDisplayID, axDisplayIDs: [CGDirectDisplayID?],
  attachedIDs: [CGDirectDisplayID]
) -> Int? {
  if let matched = axDisplayIDs.firstIndex(where: { $0 == requestedID }) {
    return matched
  }
  guard axDisplayIDs.count == 1, axDisplayIDs[0] == nil else { return nil }
  guard attachedIDs.count == 1, attachedIDs[0] == requestedID else { return nil }
  return 0
}
