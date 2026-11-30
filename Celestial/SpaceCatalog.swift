import Foundation

/// One Space on one display, as returned by `CGSCopyManagedDisplaySpaces`.
struct ParsedSpace: Equatable {
  var uuid: String
  var managedID: Int64
  var type: Int
}

/// The Spaces SkyLight reports for a single display, plus the label Celeste shows.
struct ParsedDisplay: Equatable {
  var identifier: String
  var spaces: [ParsedSpace]
  var current: ParsedSpace
  var label: String
}

/// `type` values read by yabai in src/space.c: 0 is a user desktop, 4 is full screen.
private let spaceTypeDesktop = 0
private let spaceTypeFullScreen = 4

/// Turns the `CGSCopyManagedDisplaySpaces` array into displays Celeste can match to screens.
///
/// Keys observed on macOS 26.6, and the keys yabai reads in src/display.c:
/// `Display Identifier`, `Spaces`, `Current Space`, and per Space `uuid`,
/// `ManagedSpaceID`, `type`. Older systems send `Main` as the primary display's
/// identifier. Current systems send the display UUID.
func parseManagedDisplaySpaces(_ raw: [[String: Any]]) -> [ParsedDisplay] {
  raw.compactMap(parseDisplay)
}

func spaceLabel(current: ParsedSpace, spaces: [ParsedSpace]) -> String {
  if current.type == spaceTypeDesktop {
    let desktops = spaces.filter { $0.type == spaceTypeDesktop }
    let index = desktops.firstIndex { $0.uuid == current.uuid } ?? 0
    return "Desktop \(index + 1)"
  }
  if current.type == spaceTypeFullScreen {
    return "Full Screen"
  }
  return "Space"
}

/// `Display Identifier` is either the string `Main` or the UUID from
/// `CGDisplayCreateUUIDFromDisplayID`. Comparison is case-insensitive.
func screenIndex(
  forDisplayIdentifier identifier: String, screens: [(uuid: String, isPrimary: Bool)]
) -> Int? {
  if let exact = screens.firstIndex(where: {
    $0.uuid.caseInsensitiveCompare(identifier) == .orderedSame
  }) {
    return exact
  }
  guard identifier == "Main" else { return nil }
  return screens.firstIndex { $0.isPrimary }
}

private func parseDisplay(_ raw: [String: Any]) -> ParsedDisplay? {
  guard let identifier = raw["Display Identifier"] as? String,
    let currentRaw = dictionary(raw["Current Space"]),
    let current = parseSpace(currentRaw)
  else {
    return nil
  }
  var spaces = array(raw["Spaces"]).compactMap(parseSpace)
  if !spaces.contains(where: { $0.uuid == current.uuid }) {
    spaces.append(current)
  }
  return ParsedDisplay(
    identifier: identifier,
    spaces: spaces,
    current: current,
    label: spaceLabel(current: current, spaces: spaces)
  )
}

private func parseSpace(_ raw: [String: Any]) -> ParsedSpace? {
  guard let uuid = raw["uuid"] as? String, !uuid.isEmpty else { return nil }
  return ParsedSpace(
    uuid: uuid,
    managedID: int64Value(raw["ManagedSpaceID"]) ?? 0,
    type: Int(int64Value(raw["type"]) ?? -1)
  )
}

private func dictionary(_ value: Any?) -> [String: Any]? {
  if let dictionary = value as? [String: Any] {
    return dictionary
  }
  guard let dictionary = value as? NSDictionary else { return nil }
  var result: [String: Any] = [:]
  for (key, entry) in dictionary {
    guard let key = key as? String else { continue }
    result[key] = entry
  }
  return result
}

private func array(_ value: Any?) -> [[String: Any]] {
  if let dictionaries = value as? [[String: Any]] {
    return dictionaries
  }
  guard let list = value as? [Any] else {
    guard let list = value as? NSArray else { return [] }
    return list.compactMap(dictionary)
  }
  return list.compactMap(dictionary)
}

private func int64Value(_ value: Any?) -> Int64? {
  switch value {
  case let number as NSNumber:
    return number.int64Value
  case let value as Int:
    return Int64(value)
  case let value as Int64:
    return value
  default:
    return nil
  }
}
