import AppKit
import ColorSync
import CoreGraphics
import Foundation

struct AttachedScreen {
  var uuid: String
  var isPrimary: Bool
  var name: String
  var frame: CGRect
  var scale: CGFloat
  var displayID: CGDirectDisplayID
}

struct CaptureTarget {
  var uuid: String
  var displayID: CGDirectDisplayID
  var pixelSize: CGSize
  var pointSize: CGSize
}

/// One Space on one display. `frame` is a layout rect, not the display's
/// screen rect: the Spaces of a display sit in a row, and displays stack.
struct DeskPicture {
  var displayUUID: String
  var name: String
  var frame: CGRect
  var spaceLabel: String?
  /// True when `spaceLabel` is a name the user typed. The caption is then
  /// that text alone. A generated label still picks up the display name.
  var nameIsCustom = false
  var spaceUUID: String?
  var image: CGImage?
  var isCurrent: Bool
  /// The display's origin in the global screen space. `.zero` when the
  /// picture was built without a screen, which keeps the groups stacked.
  var displayOrigin: CGPoint = .zero

  func caption(includingName: Bool) -> String {
    if nameIsCustom, let spaceLabel, let stored = storedSpaceName(spaceLabel) {
      return stored
    }
    switch (includingName, spaceLabel) {
    case (true, let label?):
      return "\(name) · \(label)"
    case (false, let label?):
      return label
    case (_, nil):
      return name
    }
  }
}

/// Trims a typed Space name. Blank means the generated label should come back.
func storedSpaceName(_ raw: String) -> String? {
  let singleLine = raw.replacingOccurrences(of: "\n", with: " ")
  let trimmed = singleLine.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !trimmed.isEmpty else { return nil }
  return trimmed
}

func resolvedSpaceLabel(generated: String, names: [String: String], uuid: String) -> (
  label: String, isCustom: Bool
) {
  guard
    let raw = names.first(where: { $0.key.caseInsensitiveCompare(uuid) == .orderedSame })?.value,
    let stored = storedSpaceName(raw)
  else {
    return (generated, false)
  }
  return (stored, true)
}

/// What to write when a caption edit ends. Matching text is left alone so
/// opening the field and pressing Return does not freeze a generated label.
enum SpaceNameCommit: Equatable {
  case unchanged
  case clear
  case set(String)
}

func spaceNameCommit(edited: String, original: String) -> SpaceNameCommit {
  let new = storedSpaceName(edited)
  let old = storedSpaceName(original)
  if new == old { return .unchanged }
  if let new { return .set(new) }
  return .clear
}

struct SpaceSnapshot {
  var screens: [AttachedScreen]
  var displays: [ParsedDisplay]

  /// Which Space is current on each display. A capture started under one
  /// signature is discarded when this changes, so a shot taken during a
  /// switch is not filed under the wrong Space.
  var signature: String {
    screens
      .sorted { $0.uuid < $1.uuid }
      .map { screen in
        let space = Self.parsed(for: screen, among: displays)?.current.uuid ?? "-"
        return "\(screen.uuid):\(space)"
      }
      .joined(separator: "|")
  }

  /// Every Space, not only the current one. Adding a Space changes this
  /// while `signature` stays put until you switch to it.
  var layoutSignature: String {
    screens
      .sorted { $0.uuid < $1.uuid }
      .map { screen in
        let spaces =
          Self.parsed(for: screen, among: displays)?.spaces.map(\.uuid).joined(separator: ",") ?? ""
        return "\(screen.uuid):\(spaces)"
      }
      .joined(separator: "|")
  }

  func spaceUUID(forDisplayUUID uuid: String) -> String? {
    guard
      let screen = screens.first(where: { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame })
    else {
      return nil
    }
    return Self.parsed(for: screen, among: displays)?.current.uuid
  }

  var captureTargets: [CaptureTarget] {
    screens.map { screen in
      CaptureTarget(
        uuid: screen.uuid,
        displayID: screen.displayID,
        pixelSize: CGSize(
          width: screen.frame.width * screen.scale,
          height: screen.frame.height * screen.scale
        ),
        pointSize: screen.frame.size
      )
    }
  }

  /// One cell per Space. Cells in a display share that display's size and
  /// sit left to right in SkyLight's order, which is Mission Control order.
  /// Rows stack bottom to top by the display's `minY`, then `minX`.
  /// Screen Recording can only photograph the Space that is on screen, so
  /// the other cells keep whatever `image` has cached for them.
  /// `names` is keyed by Space uuid. A stored name replaces the generated
  /// caption. A blank value keeps `Desktop 2` or `Full Screen`.
  func deskPictures(image: (String, String?) -> CGImage?, names: [String: String] = [:])
    -> [DeskPicture]
  {
    let ordered = screens.sorted { lhs, rhs in
      if lhs.frame.minY != rhs.frame.minY { return lhs.frame.minY < rhs.frame.minY }
      if lhs.frame.minX != rhs.frame.minX { return lhs.frame.minX < rhs.frame.minX }
      return lhs.uuid < rhs.uuid
    }
    var pictures: [DeskPicture] = []
    var rowY: CGFloat = 0
    for screen in ordered {
      let parsed = Self.parsed(for: screen, among: displays)
      let spaces = parsed?.spaces ?? []
      let cells: [(uuid: String?, label: String?, current: Bool, custom: Bool)]
      if spaces.isEmpty {
        cells = [(uuid: nil, label: nil, current: true, custom: false)]
      } else {
        cells = spaces.map { space in
          let resolved = resolvedSpaceLabel(
            generated: spaceLabel(current: space, spaces: spaces),
            names: names,
            uuid: space.uuid
          )
          return (
            uuid: space.uuid,
            label: resolved.label,
            current: space.uuid == parsed?.current.uuid,
            custom: resolved.isCustom
          )
        }
      }
      for (index, cell) in cells.enumerated() {
        pictures.append(
          DeskPicture(
            displayUUID: screen.uuid,
            name: screen.name,
            frame: CGRect(
              x: CGFloat(index) * screen.frame.width,
              y: rowY,
              width: screen.frame.width,
              height: screen.frame.height
            ),
            spaceLabel: cell.label,
            nameIsCustom: cell.custom,
            spaceUUID: cell.uuid,
            image: image(screen.uuid, cell.uuid),
            isCurrent: cell.current,
            displayOrigin: screen.frame.origin
          ))
      }
      rowY += screen.frame.height
    }
    return pictures
  }

  private static func parsed(for screen: AttachedScreen, among displays: [ParsedDisplay])
    -> ParsedDisplay?
  {
    let refs = [(uuid: screen.uuid, isPrimary: screen.isPrimary)]
    return displays.first { screenIndex(forDisplayIdentifier: $0.identifier, screens: refs) != nil }
  }
}

enum SpaceMonitor {
  static func snapshot() -> SpaceSnapshot {
    SpaceSnapshot(
      screens: attachedScreens(),
      displays: parseManagedDisplaySpaces(SkyLightSpaces.copyManagedDisplaySpaces()))
  }

  static func attachedScreens() -> [AttachedScreen] {
    var attached: [AttachedScreen] = []
    for screen in NSScreen.screens {
      if let item = attachedScreen(screen) {
        attached.append(item)
      }
    }
    return attached
  }

  static func screen(forDisplayUUID uuid: String) -> NSScreen? {
    for screen in NSScreen.screens {
      if attachedScreen(screen)?.uuid.caseInsensitiveCompare(uuid) == .orderedSame {
        return screen
      }
    }
    return nil
  }

  private static func attachedScreen(_ screen: NSScreen) -> AttachedScreen? {
    guard let displayID = displayID(of: screen), let uuid = displayUUID(displayID) else {
      return nil
    }
    return AttachedScreen(
      uuid: uuid,
      isPrimary: displayID == CGMainDisplayID(),
      name: screen.localizedName,
      frame: screen.frame,
      scale: screen.backingScaleFactor,
      displayID: displayID
    )
  }

  private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    if let id = screen.deviceDescription[key] as? CGDirectDisplayID {
      return id
    }
    if let number = screen.deviceDescription[key] as? NSNumber {
      return CGDirectDisplayID(number.uint32Value)
    }
    return nil
  }

  /// Create rule: the caller owns the returned UUID and releases it with `takeRetainedValue`.
  private static func displayUUID(_ displayID: CGDirectDisplayID) -> String? {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }
    return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String
  }
}
