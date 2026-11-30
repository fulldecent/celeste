import AppKit

/// The name drawn on a thumbnail. Small is the size the caption has always used.
enum LabelSize: String {
  case small
  case medium
  case large

  var pointSize: CGFloat {
    switch self {
    case .small: return 11
    case .medium: return 16
    case .large: return 22
    }
  }

  var menuTitle: String {
    switch self {
    case .small: return "Small"
    case .medium: return "Medium"
    case .large: return "Large"
    }
  }
}

enum LabelColorChoice: String {
  case white
  case black
  case gray
  case custom

  var menuTitle: String {
    switch self {
    case .white: return "White"
    case .black: return "Black"
    case .gray: return "Gray"
    case .custom: return "Select Color…"
    }
  }
}

struct ScreenRef: Equatable {
  var uuid: String
  var name: String
}

struct DisplayMenuEntry: Equatable {
  var uuid: String
  var title: String
  var included: Bool
  /// False for the last display that is still included. That one stays on.
  var enabled: Bool
}

struct CaptionInk: Equatable {
  var textRed: CGFloat
  var textGreen: CGFloat
  var textBlue: CGFloat
  var textAlpha: CGFloat
  var pillRed: CGFloat
  var pillGreen: CGFloat
  var pillBlue: CGFloat
  var pillAlpha: CGFloat

  var text: NSColor {
    NSColor(srgbRed: textRed, green: textGreen, blue: textBlue, alpha: textAlpha)
  }

  var pill: NSColor {
    NSColor(srgbRed: pillRed, green: pillGreen, blue: pillBlue, alpha: pillAlpha)
  }
}

func srgbComponents(of color: NSColor) -> (
  red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat
) {
  let rgb = color.usingColorSpace(.sRGB) ?? .white
  var red: CGFloat = 1
  var green: CGFloat = 1
  var blue: CGFloat = 1
  var alpha: CGFloat = 1
  rgb.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
  return (red, green, blue, alpha)
}

/// The rule between monitors. A light field gets a dark line, a dark field
/// gets a light line, and a middle gray gets the accent color so it does not
/// disappear into either.
func displaySeparatorColor(on background: NSColor) -> NSColor {
  let (red, green, blue, _) = srgbComponents(of: background)
  let luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
  if luminance > 0.72 {
    return NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1)
  }
  if luminance < 0.32 {
    return NSColor(srgbRed: 0.94, green: 0.94, blue: 0.96, alpha: 1)
  }
  return .controlAccentColor
}

func resolvedLabelColor(choice: LabelColorChoice, custom: NSColor) -> NSColor {
  switch choice {
  case .white:
    return .white
  case .black:
    return .black
  case .gray:
    return NSColor(srgbRed: 0.62, green: 0.62, blue: 0.64, alpha: 1)
  case .custom:
    return custom.usingColorSpace(.sRGB) ?? custom
  }
}

/// A light name sits on a dark pill. A dark name sits on a light pill.
func captionInk(for color: NSColor) -> CaptionInk {
  let (red, green, blue, alpha) = srgbComponents(of: color)
  let luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
  let lightText = luminance > 0.55
  return CaptionInk(
    textRed: red,
    textGreen: green,
    textBlue: blue,
    textAlpha: alpha,
    pillRed: lightText ? 0 : 1,
    pillGreen: lightText ? 0 : 1,
    pillBlue: lightText ? 0 : 1,
    pillAlpha: lightText ? 0.55 : 0.82
  )
}

/// Displays that remain after exclusions. One screen is always kept, even
/// when every uuid is on the excluded list.
func includedDisplayUUIDs(among screens: [String], excluded: Set<String>) -> [String] {
  let blocked = Set(excluded.map { $0.lowercased() })
  let included = screens.filter { !blocked.contains($0.lowercased()) }
  if included.isEmpty {
    return Array(screens.prefix(1))
  }
  return included
}

/// One row per physical display, and only when there are two or more.
/// The last included display cannot be turned off.
func displayMenuEntries(screens: [ScreenRef], excluded: Set<String>) -> [DisplayMenuEntry] {
  guard screens.count > 1 else { return [] }
  let included = includedDisplayUUIDs(among: screens.map(\.uuid), excluded: excluded)
  let includedSet = Set(included.map { $0.lowercased() })
  let titles = uniqueDisplayTitles(screens)
  return zip(screens, titles).map { screen, title in
    let on = includedSet.contains(screen.uuid.lowercased())
    return DisplayMenuEntry(
      uuid: screen.uuid, title: title, included: on, enabled: on ? included.count > 1 : true)
  }
}

func uniqueDisplayTitles(_ screens: [ScreenRef]) -> [String] {
  var counts: [String: Int] = [:]
  for screen in screens {
    counts[screen.name, default: 0] += 1
  }
  var seen: [String: Int] = [:]
  return screens.map { screen in
    guard counts[screen.name, default: 0] > 1 else { return screen.name }
    let next = seen[screen.name, default: 0] + 1
    seen[screen.name] = next
    return next == 1 ? screen.name : "\(screen.name) \(next)"
  }
}
