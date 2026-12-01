import AppKit

struct PermissionSetupState: Equatable {
  var screenRecordingGranted: Bool
  var controlGranted: Bool
  var controlSkipped: Bool
}

struct StartupPermission: Equatable {
  var setupComplete: Bool
  var showSetup: Bool
}

/// Missing Screen Recording clears a finished setup. A cleared setup is the
/// window that explains both permissions together.
func startupPermission(hasRead: Bool, setupComplete: Bool) -> StartupPermission {
  let complete = hasRead && setupComplete
  return StartupPermission(setupComplete: complete, showSetup: !complete)
}

/// Screen Recording has to be on. Control is optional once the user skips it,
/// and it is satisfied when Accessibility is already granted.
func permissionSetupCanFinish(hasRead: Bool, hasControl: Bool, controlSkipped: Bool) -> Bool {
  hasRead && (hasControl || controlSkipped)
}

enum PermissionWindowMetrics {
  static let minimumContentWidth: CGFloat = 480
  static let minimumContentHeight: CGFloat = 320
}

struct PermissionRegions: Equatable {
  var read: CGRect
  var control: CGRect
  var sideBySide: Bool
}

/// Wide windows put the read card on the left and the control card on the right.
/// Tall and narrow windows put the read card on top. The two rects do not overlap.
func permissionRegions(in size: CGSize) -> PermissionRegions {
  guard size.width > 2, size.height > 2 else {
    return PermissionRegions(read: .zero, control: .zero, sideBySide: false)
  }
  let pad = min(20, max(6, min(size.width, size.height) * 0.045))
  let gap = min(14, max(6, pad * 0.7))
  let innerWidth = size.width - pad * 2
  let innerHeight = size.height - pad * 2
  if innerWidth < 8 || innerHeight < 8 {
    let half = size.height / 2
    return PermissionRegions(
      read: CGRect(x: 0, y: half, width: size.width, height: half),
      control: CGRect(x: 0, y: 0, width: size.width, height: half),
      sideBySide: false
    )
  }
  let sideBySide = size.width >= size.height && size.width >= 460
  if sideBySide {
    let width = (innerWidth - gap) / 2
    return PermissionRegions(
      read: CGRect(x: pad, y: pad, width: width, height: innerHeight),
      control: CGRect(x: pad + width + gap, y: pad, width: width, height: innerHeight),
      sideBySide: true
    )
  }
  let height = (innerHeight - gap) / 2
  return PermissionRegions(
    read: CGRect(x: pad, y: pad + height + gap, width: innerWidth, height: height),
    control: CGRect(x: pad, y: pad, width: innerWidth, height: height),
    sideBySide: false
  )
}

/// The read card is required. The control card can be skipped.
final class PermissionSetupView: NSView {
  var onAllowRead: (() -> Void)?
  var onAllowControl: (() -> Void)?
  var onSkipControl: (() -> Void)?

  private let readCard = PermissionCard(
    title: "Read the screen",
    body:
      "Required. Celeste photographs each display to draw the thumbnail. Allow it, then quit Celeste and open it again.",
    symbolName: "display",
    symbolDescription: "A display",
    emphasized: true,
    buttonTitles: ["Allow Screen Recording"]
  )
  private let controlCard = PermissionCard(
    title: "Control the screen",
    body:
      "Optional. A click on a thumbnail switches to that Space. The thumbnails still show if you skip this.",
    symbolName: "hand.point.up.left.fill",
    symbolDescription: "A hand pointing at the screen",
    emphasized: false,
    buttonTitles: ["Allow Control", "Skip"]
  )

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    // The field behind these cards is white, including when the thumbnail
    // background is black and when macOS is dark. Light appearance keeps the
    // label, the icon, the buttons, and the card fill on that white.
    appearance = NSAppearance(named: .aqua)
    readCard.buttons[0].target = self
    readCard.buttons[0].action = #selector(allowRead)
    controlCard.buttons[0].target = self
    controlCard.buttons[0].action = #selector(allowControl)
    controlCard.buttons[1].target = self
    controlCard.buttons[1].action = #selector(skipControl)
    addSubview(readCard)
    addSubview(controlCard)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  func apply(_ state: PermissionSetupState) {
    readCard.setRole(state.screenRecordingGranted ? "Required · on" : "Required")
    readCard.buttons[0].title = state.screenRecordingGranted ? "Allowed" : "Allow Screen Recording"
    readCard.buttons[0].isEnabled = !state.screenRecordingGranted

    if state.controlGranted {
      controlCard.setRole("Optional · on")
      controlCard.buttons[0].title = "Allowed"
      controlCard.buttons[0].isEnabled = false
      controlCard.buttons[1].title = "Skip"
      controlCard.buttons[1].isEnabled = false
      controlCard.buttons[1].isHidden = true
    } else if state.controlSkipped {
      controlCard.setRole("Optional · skipped")
      controlCard.buttons[0].title = "Allow Control"
      controlCard.buttons[0].isEnabled = true
      controlCard.buttons[1].title = "Skipped"
      controlCard.buttons[1].isEnabled = false
      controlCard.buttons[1].isHidden = false
    } else {
      controlCard.setRole("Optional")
      controlCard.buttons[0].title = "Allow Control"
      controlCard.buttons[0].isEnabled = true
      controlCard.buttons[1].title = "Skip"
      controlCard.buttons[1].isEnabled = true
      controlCard.buttons[1].isHidden = false
    }
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let regions = permissionRegions(in: bounds.size)
    readCard.frame = regions.read
    controlCard.frame = regions.control
  }

  @objc private func allowRead() {
    onAllowRead?()
  }

  @objc private func allowControl() {
    onAllowControl?()
  }

  @objc private func skipControl() {
    onSkipControl?()
  }
}

private final class PermissionCard: NSView {
  let buttons: [NSButton]
  private let iconView = NSImageView()
  private let titleField = NSTextField(labelWithString: "")
  private let roleField = NSTextField(labelWithString: "")
  private let bodyField = NSTextField(wrappingLabelWithString: "")
  private let emphasized: Bool

  init(
    title: String, body: String, symbolName: String, symbolDescription: String, emphasized: Bool,
    buttonTitles: [String]
  ) {
    self.emphasized = emphasized
    buttons = buttonTitles.map { title in
      let button = NSButton(title: title, target: nil, action: nil)
      button.bezelStyle = .rounded
      button.setButtonType(.momentaryPushIn)
      return button
    }
    super.init(frame: .zero)
    appearance = NSAppearance(named: .aqua)
    wantsLayer = true
    clipsToBounds = true
    layer?.cornerRadius = 14
    titleField.stringValue = title
    titleField.font = .systemFont(ofSize: 16, weight: .semibold)
    titleField.textColor = .labelColor
    titleField.maximumNumberOfLines = 2
    titleField.lineBreakMode = .byWordWrapping
    if let cell = titleField.cell as? NSTextFieldCell {
      cell.wraps = true
      cell.truncatesLastVisibleLine = true
    }
    roleField.font = .systemFont(ofSize: 12, weight: .medium)
    roleField.textColor = .secondaryLabelColor
    roleField.lineBreakMode = .byTruncatingTail
    bodyField.stringValue = body
    bodyField.font = .systemFont(ofSize: 13)
    bodyField.textColor = .labelColor
    if let cell = bodyField.cell as? NSTextFieldCell {
      cell.truncatesLastVisibleLine = true
      cell.wraps = true
    }
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.image = symbolImage(named: symbolName, description: symbolDescription)
    iconView.contentTintColor = emphasized ? .labelColor : .secondaryLabelColor
    iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 36, weight: .medium)
    addSubview(iconView)
    addSubview(titleField)
    addSubview(roleField)
    addSubview(bodyField)
    for button in buttons {
      addSubview(button)
    }
    updateChrome()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  func setRole(_ text: String) {
    roleField.stringValue = text
  }

  override func layout() {
    super.layout()
    updateChrome()
    let width = bounds.width
    let height = bounds.height
    let textViews: [NSView] = [iconView, titleField, roleField, bodyField]
    guard width >= 8, height >= 8 else {
      for view in textViews {
        view.isHidden = true
        view.frame = .zero
      }
      for button in buttons where !button.isHidden {
        button.frame = bounds
      }
      return
    }

    let pad = min(16, max(6, min(width, height) * 0.07))
    let textWidth = max(0, width - pad * 2)
    let visibleButtons = buttons.filter { !$0.isHidden }
    for button in buttons where button.isHidden {
      button.frame = .zero
    }

    let shortSide = min(width, height)
    let titleSize = min(17, max(11, shortSide * 0.09))
    let roleSize = min(12, max(10, titleSize * 0.75))
    let bodySize = min(13, max(10, titleSize * 0.82))
    titleField.font = .systemFont(ofSize: titleSize, weight: .semibold)
    roleField.font = .systemFont(ofSize: roleSize, weight: .medium)
    bodyField.font = .systemFont(ofSize: bodySize)
    let buttonFontSize = min(13, max(10, titleSize * 0.8))
    for button in visibleButtons {
      button.font = .systemFont(ofSize: buttonFontSize)
    }

    let buttonGap: CGFloat = 8
    let stackButtons = visibleButtons.count > 1 && textWidth < 240 && height >= 160
    let rows = visibleButtons.isEmpty ? 0 : (stackButtons ? visibleButtons.count : 1)
    var buttonHeight = min(30, max(18, shortSide * 0.16))
    var blockHeight =
      rows == 0 ? 0 : buttonHeight * CGFloat(rows) + buttonGap * CGFloat(max(rows - 1, 0))
    let maxBlock = max(0, height - pad * 2 - titleSize - 8)
    if blockHeight > maxBlock, rows > 0 {
      let gaps = buttonGap * CGFloat(max(rows - 1, 0))
      let available = maxBlock - gaps
      buttonHeight = max(1, available / CGFloat(rows))
      blockHeight = buttonHeight * CGFloat(rows) + gaps
      if blockHeight > height - pad {
        buttonHeight = max(1, (height - pad * 2) / CGFloat(rows))
        blockHeight = buttonHeight * CGFloat(rows)
      }
    }

    if stackButtons {
      var y = pad + blockHeight - buttonHeight
      for button in visibleButtons {
        button.frame = NSRect(x: pad, y: y, width: textWidth, height: buttonHeight)
        y -= buttonHeight + buttonGap
      }
    } else if visibleButtons.count == 1 {
      visibleButtons[0].frame = NSRect(x: pad, y: pad, width: textWidth, height: buttonHeight)
    } else if !visibleButtons.isEmpty {
      let count = CGFloat(visibleButtons.count)
      let each = (textWidth - buttonGap * (count - 1)) / count
      var x = pad
      for button in visibleButtons {
        button.frame = NSRect(x: x, y: pad, width: max(0, each), height: buttonHeight)
        x += each + buttonGap
      }
    }

    let contentBottom = pad + blockHeight + (rows == 0 ? 0 : 8)
    let top = height - pad
    let room = top - contentBottom
    let iconSide = min(48, max(0, min(textWidth * 0.34, room * 0.55)))
    let showIcon = iconSide >= 16 && textWidth > iconSide + 36
    iconView.isHidden = !showIcon
    if showIcon {
      iconView.symbolConfiguration = NSImage.SymbolConfiguration(
        pointSize: iconSide * 0.7, weight: .medium)
      iconView.frame = NSRect(x: pad, y: top - iconSide, width: iconSide, height: iconSide)
    } else {
      iconView.frame = .zero
    }

    let textX = showIcon ? iconView.frame.maxX + 8 : pad
    let headerWidth = max(0, width - pad - textX)
    titleField.preferredMaxLayoutWidth = headerWidth
    let measuredTitle =
      titleField.cell?.cellSize(
        forBounds: NSRect(x: 0, y: 0, width: max(headerWidth, 1), height: titleSize * 2 + 8)
      ).height ?? (titleSize + 3)
    let titleHeight = min(titleSize * 2 + 8, max(titleSize + 3, measuredTitle))
    let showTitle = headerWidth >= 24 && room >= titleSize + 3
    titleField.isHidden = !showTitle
    if showTitle {
      titleField.frame = NSRect(
        x: textX, y: top - titleHeight, width: headerWidth, height: titleHeight)
    } else {
      titleField.frame = .zero
    }

    let roleHeight = roleSize + 2
    let belowTitle = showTitle ? titleField.frame.minY - 2 : top
    let showRole = showTitle && headerWidth >= 24 && belowTitle - roleHeight >= contentBottom
    roleField.isHidden = !showRole
    if showRole {
      roleField.frame = NSRect(
        x: textX, y: belowTitle - roleHeight, width: headerWidth, height: roleHeight)
    } else {
      roleField.frame = .zero
    }

    let headerBottom: CGFloat = {
      if showIcon { return iconView.frame.minY }
      if showRole { return roleField.frame.minY }
      if showTitle { return titleField.frame.minY }
      return top
    }()
    let textBottom = min(
      showTitle ? titleField.frame.minY : top, showRole ? roleField.frame.minY : top)
    let bodyTop = min(headerBottom, textBottom) - 6
    let bodyHeight = bodyTop - contentBottom
    let showBody = bodyHeight >= bodySize + 4 && textWidth >= 24
    bodyField.isHidden = !showBody
    if showBody {
      bodyField.preferredMaxLayoutWidth = textWidth
      bodyField.frame = NSRect(x: pad, y: contentBottom, width: textWidth, height: bodyHeight)
    } else {
      bodyField.frame = .zero
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateChrome()
  }

  private func updateChrome() {
    let fill =
      emphasized
      ? NSColor.controlAccentColor.withAlphaComponent(0.18)
      : NSColor.controlBackgroundColor
    let border = emphasized ? NSColor.controlAccentColor : NSColor.separatorColor
    // Catalog colors drop their alpha when asked for cgColor. Resolve in
    // sRGB or the required card paints solid accent and hides its icon.
    layer?.backgroundColor = cgColor(from: fill)
    layer?.borderColor = cgColor(from: border)
    layer?.borderWidth = emphasized ? 1.5 : 1
  }

  private func cgColor(from color: NSColor) -> CGColor {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 1
    effectiveAppearance.performAsCurrentDrawingAppearance {
      let resolved = color.usingColorSpace(.sRGB) ?? color
      resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    }
    return CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
  }
}

private func symbolImage(named name: String, description: String) -> NSImage? {
  if let image = NSImage(systemSymbolName: name, accessibilityDescription: description) {
    return image
  }
  let fallback = name.hasSuffix(".fill") ? String(name.dropLast(5)) : "circle"
  return NSImage(systemSymbolName: fallback, accessibilityDescription: description)
}
