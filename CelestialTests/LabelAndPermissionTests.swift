import AppKit
import XCTest

@testable import Celestial

final class LabelAndPermissionTests: XCTestCase {
  func testLabelChoicesRoundTripThroughPreferences() {
    let suite = "CelestialTests.labels.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    preferences.register()
    XCTAssertEqual(preferences.labelSize, .small)
    XCTAssertEqual(preferences.backgroundColorChoice, .white)

    preferences.labelSize = .large
    preferences.backgroundColorChoice = .black
    XCTAssertEqual(preferences.labelSize.pointSize, 22)
    XCTAssertEqual(preferences.backgroundColorChoice, .black)

    preferences.backgroundColorChoice = .custom
    preferences.customBackgroundColor = NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)
    let stored = srgbComponents(of: preferences.backgroundColor)
    XCTAssertEqual(stored.red, 0.2, accuracy: 0.01)
    XCTAssertEqual(stored.green, 0.4, accuracy: 0.01)
    XCTAssertEqual(stored.blue, 0.6, accuracy: 0.01)
  }

  func testWelcomeCardsStayLightWhenTheWindowIsDark() {
    let previous = NSApp.appearance
    NSApp.appearance = NSAppearance(named: .darkAqua)
    defer { NSApp.appearance = previous }
    let view = PermissionSetupView(frame: NSRect(x: 0, y: 0, width: 720, height: 420))
    view.apply(
      PermissionSetupState(
        screenRecordingGranted: false, controlGranted: false, controlSkipped: false))
    view.layoutSubtreeIfNeeded()

    XCTAssertEqual(NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .darkAqua)
    XCTAssertEqual(view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .aqua)
    for card in view.subviews {
      XCTAssertEqual(card.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .aqua)
      let fill = compositedCardFill(card)
      let fillLuminance = luminance(of: fill)
      XCTAssertGreaterThan(fillLuminance, 0.72, "card fill \(fillLuminance)")
      var sawText = false
      func walk(_ candidate: NSView) {
        if let field = candidate as? NSTextField, !field.isHidden, !field.stringValue.isEmpty {
          let ink = luminance(of: resolvedColor(field.textColor ?? .labelColor, in: field))
          XCTAssertLessThan(ink, 0.35, field.stringValue)
          sawText = true
        }
        if let icon = candidate as? NSImageView, !icon.isHidden, let tint = icon.contentTintColor {
          XCTAssertLessThan(luminance(of: resolvedColor(tint, in: icon)), 0.45)
        }
        if let button = candidate as? NSButton, !button.isHidden {
          XCTAssertEqual(button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .aqua)
        }
        for subview in candidate.subviews {
          walk(subview)
        }
      }
      walk(card)
      XCTAssertTrue(sawText)
    }
  }

  func testTheWelcomeWindowStaysWhiteWhenThumbnailsAreBlack() {
    let suite = "CelestialTests.welcome.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    preferences.register()
    preferences.backgroundColorChoice = .black
    let coordinator = WindowCoordinator(preferences: preferences)
    coordinator.showPermissionSetup(
      PermissionSetupState(
        screenRecordingGranted: false, controlGranted: false, controlSkipped: false))
    guard let panel = coordinator.panelToFillDisplay() else {
      XCTFail("the welcome window did not open")
      return
    }
    let field = srgbComponents(of: panel.thumbnailView.backgroundFill)
    XCTAssertEqual(field.red, 1, accuracy: 0.01)
    XCTAssertEqual(field.green, 1, accuracy: 0.01)
    XCTAssertEqual(field.blue, 1, accuracy: 0.01)
    panel.close()
  }

  func testTheMonitorLineFollowsTheBackground() {
    let onWhite = srgbComponents(of: displaySeparatorColor(on: .white))
    let onBlack = srgbComponents(of: displaySeparatorColor(on: .black))
    let onGray = displaySeparatorColor(
      on: NSColor(srgbRed: 0.62, green: 0.62, blue: 0.64, alpha: 1))
    XCTAssertLessThan(onWhite.red, 0.3)
    XCTAssertGreaterThan(onBlack.red, 0.8)
    XCTAssertEqual(onGray, .controlAccentColor)
  }

  func testCaptionInkFlipsThePillForDarkText() {
    let white = captionInk(for: .white)
    XCTAssertEqual(white.pillRed, 0, accuracy: 0.001)
    XCTAssertEqual(white.pillAlpha, 0.55, accuracy: 0.001)

    let black = captionInk(for: .black)
    XCTAssertEqual(black.pillRed, 1, accuracy: 0.001)
    XCTAssertEqual(black.pillAlpha, 0.82, accuracy: 0.001)

    let gray = captionInk(for: resolvedLabelColor(choice: .gray, custom: .white))
    XCTAssertGreaterThan(gray.textRed, 0.5)
    XCTAssertEqual(gray.pillRed, 0, accuracy: 0.001)
  }

  func testADisplayListAlwaysKeepsOneScreen() {
    XCTAssertEqual(
      includedDisplayUUIDs(among: ["A", "B", "C"], excluded: ["A", "b", "c"]),
      ["A"]
    )
    XCTAssertEqual(
      includedDisplayUUIDs(among: ["A", "B"], excluded: ["a"]),
      ["B"]
    )
    XCTAssertEqual(includedDisplayUUIDs(among: [], excluded: ["A"]), [])
  }

  func testDisplayMenuOmitsASingleScreenAndLocksTheLastOne() {
    XCTAssertTrue(
      displayMenuEntries(screens: [ScreenRef(uuid: "A", name: "Main")], excluded: []).isEmpty)

    let both = displayMenuEntries(
      screens: [
        ScreenRef(uuid: "A", name: "LG UltraFine"),
        ScreenRef(uuid: "B", name: "LG UltraFine"),
      ],
      excluded: []
    )
    XCTAssertEqual(both.map(\.title), ["LG UltraFine", "LG UltraFine 2"])
    XCTAssertTrue(both.allSatisfy { $0.included && $0.enabled })

    let last = displayMenuEntries(
      screens: [
        ScreenRef(uuid: "A", name: "One"),
        ScreenRef(uuid: "B", name: "Two"),
        ScreenRef(uuid: "C", name: "Three"),
      ],
      excluded: ["A", "C"]
    )
    XCTAssertEqual(last.map(\.included), [false, true, false])
    XCTAssertEqual(last.map(\.enabled), [true, false, true])
  }

  func testToggleDisplayRefusesToExcludeTheLastScreen() {
    let suite = "CelestialTests.displays.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    let screens = ["A", "B"]
    preferences.toggleDisplay("B", among: screens)
    XCTAssertEqual(preferences.excludedDisplayUUIDs, ["B"])
    preferences.toggleDisplay("A", among: screens)
    XCTAssertEqual(preferences.excludedDisplayUUIDs, ["B"])
    preferences.toggleDisplay("b", among: screens)
    XCTAssertTrue(preferences.excludedDisplayUUIDs.isEmpty)
  }

  func testStartupPermissionResetsWhenScreenRecordingIsMissing() {
    XCTAssertEqual(
      startupPermission(hasRead: false, setupComplete: true),
      StartupPermission(setupComplete: false, showSetup: true)
    )
    XCTAssertEqual(
      startupPermission(hasRead: true, setupComplete: true),
      StartupPermission(setupComplete: true, showSetup: false)
    )
    XCTAssertEqual(
      startupPermission(hasRead: true, setupComplete: false),
      StartupPermission(setupComplete: false, showSetup: true)
    )
    XCTAssertFalse(permissionSetupCanFinish(hasRead: false, hasControl: true, controlSkipped: true))
    XCTAssertFalse(
      permissionSetupCanFinish(hasRead: true, hasControl: false, controlSkipped: false))
    XCTAssertTrue(permissionSetupCanFinish(hasRead: true, hasControl: false, controlSkipped: true))
    XCTAssertTrue(permissionSetupCanFinish(hasRead: true, hasControl: true, controlSkipped: false))
  }

  func testPermissionRegionsSplitWideAndTallWindows() {
    let wide = permissionRegions(in: CGSize(width: 800, height: 400))
    XCTAssertTrue(wide.sideBySide)
    XCTAssertLessThan(wide.read.maxX, wide.control.minX)
    XCTAssertTrue(wide.read.intersection(wide.control).isNull)

    let tall = permissionRegions(in: CGSize(width: 400, height: 800))
    XCTAssertFalse(tall.sideBySide)
    XCTAssertGreaterThanOrEqual(tall.read.minY, tall.control.maxY)
    XCTAssertTrue(tall.read.intersection(tall.control).isNull)

    let shortOfTheSideBySideFloor = permissionRegions(in: CGSize(width: 400, height: 200))
    XCTAssertFalse(shortOfTheSideBySideFloor.sideBySide)

    let tiny = permissionRegions(in: CGSize(width: 1, height: 1))
    XCTAssertEqual(tiny.read, .zero)
    XCTAssertEqual(tiny.control, .zero)
  }

  func testPermissionCardsStayInsideAndStayDistinct() {
    let cases: [(String, CGSize, Bool)] = [
      ("wide", CGSize(width: 720, height: 405), true),
      (
        "minimum",
        CGSize(
          width: PermissionWindowMetrics.minimumContentWidth,
          height: PermissionWindowMetrics.minimumContentHeight), true
      ),
      ("tall", CGSize(width: 480, height: 860), true),
      ("letterbox", CGSize(width: 1100, height: 320), true),
      ("small", CGSize(width: 180, height: 100), false),
    ]
    for (name, size, expectCopy) in cases {
      let view = PermissionSetupView(frame: NSRect(origin: .zero, size: size))
      view.apply(
        PermissionSetupState(
          screenRecordingGranted: false,
          controlGranted: false,
          controlSkipped: false
        ))
      view.layoutSubtreeIfNeeded()
      XCTAssertEqual(view.subviews.count, 2, name)
      let read = view.subviews[0]
      let control = view.subviews[1]
      XCTAssertTrue(view.bounds.contains(read.frame), name)
      XCTAssertTrue(view.bounds.contains(control.frame), name)
      XCTAssertTrue(read.frame.intersection(control.frame).isNull, name)
      if size.width >= size.height && size.width >= 460 {
        XCTAssertLessThan(read.frame.midX, control.frame.midX, name)
      } else {
        XCTAssertGreaterThanOrEqual(read.frame.minY, control.frame.maxY, name)
      }
      assertContentsInside(read, name: name)
      assertContentsInside(control, name: name)
      let titles = buttonTitles(in: view)
      XCTAssertTrue(titles.contains("Allow Screen Recording"), name)
      XCTAssertTrue(titles.contains("Allow Control"), name)
      XCTAssertTrue(titles.contains("Skip"), name)
      if expectCopy {
        XCTAssertTrue(visibleText(in: read).contains("Read the screen"), name)
        XCTAssertTrue(visibleText(in: read).contains("Required"), name)
        XCTAssertFalse(visibleText(in: read).filter { $0.contains("photographs") }.isEmpty, name)
        XCTAssertTrue(visibleText(in: control).contains("Control the screen"), name)
        XCTAssertFalse(visibleText(in: control).filter { $0.contains("Optional") }.isEmpty, name)
        XCTAssertNotNil(visibleIcon(in: read), name)
        XCTAssertNotNil(visibleIcon(in: control), name)
      }
    }
  }

  func testPermissionButtonsFollowEachChoice() {
    let view = PermissionSetupView(frame: NSRect(x: 0, y: 0, width: 720, height: 405))
    view.apply(
      PermissionSetupState(
        screenRecordingGranted: true, controlGranted: true, controlSkipped: false))
    view.layoutSubtreeIfNeeded()
    XCTAssertEqual(buttonTitles(in: view), ["Allowed", "Allowed"])
    XCTAssertTrue(buttons(in: view).allSatisfy { $0.isEnabled == false })

    view.apply(
      PermissionSetupState(
        screenRecordingGranted: false, controlGranted: false, controlSkipped: true))
    view.layoutSubtreeIfNeeded()
    let skipped = buttons(in: view)
    XCTAssertEqual(skipped.map(\.title), ["Allow Screen Recording", "Allow Control", "Skipped"])
    XCTAssertTrue(skipped[0].isEnabled)
    XCTAssertTrue(skipped[1].isEnabled)
    XCTAssertFalse(skipped[2].isEnabled)
  }

  private func luminance(of color: NSColor) -> CGFloat {
    let parts = srgbComponents(of: color)
    return (0.2126 * parts.red) + (0.7152 * parts.green) + (0.0722 * parts.blue)
  }

  private func resolvedColor(_ color: NSColor, in view: NSView) -> NSColor {
    var resolved = color
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
      resolved = color.usingColorSpace(.sRGB) ?? color
    }
    return resolved
  }

  /// The required card stores a translucent accent. Composite it on the white field.
  private func compositedCardFill(_ card: NSView) -> NSColor {
    guard let layerColor = card.layer?.backgroundColor else { return .black }
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let converted =
      layerColor.converted(to: space, intent: .defaultIntent, options: nil) ?? layerColor
    let parts = converted.components ?? [0, 0, 0, 1]
    let red = parts.indices.contains(0) ? parts[0] : 0
    let green = parts.indices.contains(1) ? parts[1] : red
    let blue = parts.indices.contains(2) ? parts[2] : red
    let alpha = converted.alpha
    return NSColor(
      srgbRed: red * alpha + (1 - alpha),
      green: green * alpha + (1 - alpha),
      blue: blue * alpha + (1 - alpha),
      alpha: 1
    )
  }

  private func buttons(in view: NSView) -> [NSButton] {
    var found: [NSButton] = []
    func walk(_ view: NSView) {
      for subview in view.subviews {
        if let button = subview as? NSButton, !button.isHidden {
          found.append(button)
        }
        walk(subview)
      }
    }
    walk(view)
    return found
  }

  private func buttonTitles(in view: NSView) -> [String] {
    buttons(in: view).map(\.title)
  }

  private func visibleText(in view: NSView) -> [String] {
    var found: [String] = []
    func walk(_ view: NSView) {
      for subview in view.subviews {
        if let field = subview as? NSTextField, !field.isHidden, !field.stringValue.isEmpty {
          found.append(field.stringValue)
        }
        walk(subview)
      }
    }
    walk(view)
    return found
  }

  private func visibleIcon(in view: NSView) -> NSImageView? {
    for subview in view.subviews {
      if let icon = subview as? NSImageView, !icon.isHidden, icon.image != nil {
        return icon
      }
    }
    return nil
  }

  private func assertContentsInside(_ view: NSView, name: String) {
    for subview in view.subviews
    where !subview.isHidden && subview.frame.width > 0 && subview.frame.height > 0 {
      XCTAssertTrue(
        view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(subview.frame),
        "\(name) \(subview.frame) outside \(view.bounds)")
    }
  }
}
