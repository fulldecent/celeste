import AppKit

enum WindowArrangement: String {
  case unified
  case perScreen
}

/// Opacity stops at 20%. A window at 0% is still on screen and hard to find again.
final class Preferences {
  static let minimumOpacity = 0.2
  /// Custom Space names survive quitting, then lapse.
  static let spaceNameLifetime: TimeInterval = 96 * 60 * 60

  private enum Key {
    static let arrangement = "arrangement"
    static let opacity = "opacity"
    static let floatOnTop = "floatOnTop"
    static let frames = "windowFrames"
    static let spaceNames = "spaceNames"
    static let spaceNamesSavedAt = "spaceNamesSavedAt"
    static let labelSize = "labelSize"
    static let backgroundColor = "backgroundColor"
    static let customBackgroundColor = "customBackgroundColor"
    static let excludedDisplays = "excludedDisplays"
    static let permissionSetupComplete = "permissionSetupComplete"
    static let controlSkipped = "controlSkipped"
  }

  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  func register() {
    defaults.register(defaults: [
      Key.arrangement: WindowArrangement.unified.rawValue,
      Key.opacity: 1.0,
      Key.floatOnTop: true,
      Key.labelSize: LabelSize.small.rawValue,
      Key.backgroundColor: LabelColorChoice.white.rawValue,
    ])
  }

  var arrangement: WindowArrangement {
    get { WindowArrangement(rawValue: defaults.string(forKey: Key.arrangement) ?? "") ?? .unified }
    set { defaults.set(newValue.rawValue, forKey: Key.arrangement) }
  }

  var opacity: Double {
    get { min(1, max(Self.minimumOpacity, defaults.double(forKey: Key.opacity))) }
    set { defaults.set(min(1, max(Self.minimumOpacity, newValue)), forKey: Key.opacity) }
  }

  var floatOnTop: Bool {
    get { defaults.object(forKey: Key.floatOnTop) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.floatOnTop) }
  }

  var labelSize: LabelSize {
    get { LabelSize(rawValue: defaults.string(forKey: Key.labelSize) ?? "") ?? .small }
    set { defaults.set(newValue.rawValue, forKey: Key.labelSize) }
  }

  var backgroundColorChoice: LabelColorChoice {
    get {
      LabelColorChoice(rawValue: defaults.string(forKey: Key.backgroundColor) ?? "") ?? .white
    }
    set { defaults.set(newValue.rawValue, forKey: Key.backgroundColor) }
  }

  var customBackgroundColor: NSColor {
    get { storedColor(defaults.string(forKey: Key.customBackgroundColor)) ?? .white }
    set { defaults.set(storedColorString(newValue), forKey: Key.customBackgroundColor) }
  }

  /// The field behind the thumbnails. White is the color it starts on.
  var backgroundColor: NSColor {
    resolvedLabelColor(choice: backgroundColorChoice, custom: customBackgroundColor)
  }

  /// Screen Recording was missing at launch, or the two-permission window
  /// has not been finished yet.
  var permissionSetupComplete: Bool {
    get { defaults.bool(forKey: Key.permissionSetupComplete) }
    set { defaults.set(newValue, forKey: Key.permissionSetupComplete) }
  }

  var controlSkipped: Bool {
    get { defaults.bool(forKey: Key.controlSkipped) }
    set { defaults.set(newValue, forKey: Key.controlSkipped) }
  }

  var excludedDisplayUUIDs: Set<String> {
    get { Set(defaults.stringArray(forKey: Key.excludedDisplays) ?? []) }
    set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: Key.excludedDisplays)
      } else {
        defaults.set(newValue.sorted(), forKey: Key.excludedDisplays)
      }
    }
  }

  func toggleDisplay(_ uuid: String, among screens: [String]) {
    let included = includedDisplayUUIDs(among: screens, excluded: excludedDisplayUUIDs)
    let isOn = included.contains { $0.caseInsensitiveCompare(uuid) == .orderedSame }
    if isOn {
      guard included.count > 1 else { return }
      var excluded = excludedDisplayUUIDs
      excluded.insert(uuid)
      excludedDisplayUUIDs = excluded
    } else {
      excludedDisplayUUIDs = Set(
        excludedDisplayUUIDs.filter { $0.caseInsensitiveCompare(uuid) != .orderedSame })
    }
  }

  func frame(for key: String) -> NSRect? {
    guard let stored = defaults.dictionary(forKey: Key.frames)?[key] as? String else { return nil }
    let parts = stored.split(separator: ",").compactMap { Double($0) }
    guard parts.count == 4, parts[2] > 1, parts[3] > 1 else { return nil }
    return NSRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
  }

  func setFrame(_ frame: NSRect, for key: String) {
    var stored = defaults.dictionary(forKey: Key.frames) ?? [:]
    stored[key] = "\(frame.origin.x),\(frame.origin.y),\(frame.size.width),\(frame.size.height)"
    defaults.set(stored, forKey: Key.frames)
  }

  /// Names the user typed, keyed by Space uuid. Missing and blank entries
  /// fall back to the generated label.
  var spaceNames: [String: String] {
    guard let stored = defaults.dictionary(forKey: Key.spaceNames) else { return [:] }
    var names: [String: String] = [:]
    for (key, value) in stored {
      guard let text = value as? String, let kept = storedSpaceName(text) else { continue }
      names[key] = kept
    }
    return names
  }

  func setSpaceName(_ name: String, for uuid: String) {
    guard !uuid.isEmpty else { return }
    var stored = defaults.dictionary(forKey: Key.spaceNames) ?? [:]
    for key in stored.keys where key.caseInsensitiveCompare(uuid) == .orderedSame {
      stored.removeValue(forKey: key)
    }
    if let kept = storedSpaceName(name) {
      stored[uuid] = kept
    }
    if stored.isEmpty {
      defaults.removeObject(forKey: Key.spaceNames)
      defaults.removeObject(forKey: Key.spaceNamesSavedAt)
    } else {
      defaults.set(stored, forKey: Key.spaceNames)
      noteSpaceNamesSaved()
    }
  }

  /// Marks the names as saved now. Quitting calls this so the 96 hours start
  /// when the app exits, not when the name was first typed.
  func noteSpaceNamesSaved(at now: Date = Date()) {
    guard defaults.dictionary(forKey: Key.spaceNames) != nil else { return }
    defaults.set(now.timeIntervalSince1970, forKey: Key.spaceNamesSavedAt)
  }

  /// Drops every saved name once the quit is more than 96 hours old.
  /// Names written by an older build have no timestamp and are kept, then stamped.
  func expireSpaceNames(at now: Date = Date()) {
    guard defaults.dictionary(forKey: Key.spaceNames) != nil else { return }
    let savedAt = defaults.double(forKey: Key.spaceNamesSavedAt)
    guard savedAt > 0 else {
      noteSpaceNamesSaved(at: now)
      return
    }
    guard now.timeIntervalSince1970 - savedAt > Self.spaceNameLifetime else { return }
    defaults.removeObject(forKey: Key.spaceNames)
    defaults.removeObject(forKey: Key.spaceNamesSavedAt)
  }

  /// Drops names whose Space is gone. An empty list is not proof that every
  /// Space was deleted, so it leaves the saved names alone.
  func retainSpaceNames(stillPresent live: Set<String>) {
    let liveKeys = Set(live.map { $0.lowercased() }.filter { !$0.isEmpty })
    guard !liveKeys.isEmpty else { return }
    guard var stored = defaults.dictionary(forKey: Key.spaceNames) else { return }
    let doomed = stored.keys.filter { !liveKeys.contains($0.lowercased()) }
    guard !doomed.isEmpty else { return }
    for key in doomed {
      stored.removeValue(forKey: key)
    }
    if stored.isEmpty {
      defaults.removeObject(forKey: Key.spaceNames)
      defaults.removeObject(forKey: Key.spaceNamesSavedAt)
    } else {
      defaults.set(stored, forKey: Key.spaceNames)
    }
  }

  private func storedColorString(_ color: NSColor) -> String {
    let parts = srgbComponents(of: color)
    return "\(parts.red),\(parts.green),\(parts.blue),\(parts.alpha)"
  }

  private func storedColor(_ stored: String?) -> NSColor? {
    guard let stored else { return nil }
    let parts = stored.split(separator: ",").compactMap { Double($0) }
    guard parts.count == 4 else { return nil }
    return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
  }
}
