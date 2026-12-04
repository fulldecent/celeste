import AppKit
import XCTest

@testable import Celestial

final class WindowChromeTests: XCTestCase {
  func testUtilityChromeIsShorterThanANormalWindow() {
    let content = NSRect(x: 0, y: 0, width: 320, height: 180)
    let utility = ThumbnailPanel(contentRect: content, title: "Celeste", frameKey: "test")
    let normal = NSWindow(
      contentRect: content,
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    XCTAssertTrue(utility.styleMask.contains(.utilityWindow))
    XCTAssertFalse(utility.hidesOnDeactivate)
    XCTAssertFalse(utility.isReleasedWhenClosed)
    let normalChrome = normal.frame.height - normal.contentLayoutRect.height
    XCTAssertLessThan(utility.chromeHeight, normalChrome)
  }

  func testClosingTheLastWindowAsksToQuit() {
    let suite = "CelestialTests.close.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    preferences.register()
    preferences.arrangement = .perScreen
    let coordinator = WindowCoordinator(preferences: preferences)
    var quits = 0
    coordinator.onUserClosedWindow = { quits += 1 }
    coordinator.show(pictures: [
      samplePicture(display: "A", origin: CGPoint(x: 0, y: 0)),
      samplePicture(display: "B", origin: CGPoint(x: 2000, y: 0)),
    ])
    let open = coordinator.openPanels
    XCTAssertEqual(open.count, 2)
    open[0].close()
    XCTAssertEqual(quits, 0)
    open[1].close()
    XCTAssertEqual(quits, 1)

    quits = 0
    coordinator.showPermissionSetup(
      PermissionSetupState(
        screenRecordingGranted: false, controlGranted: false, controlSkipped: false))
    coordinator.openPanels.forEach { $0.close() }
    XCTAssertEqual(quits, 1)
  }

  func testTheWindowDoesNotLockAnAspectRatio() {
    let panel = ThumbnailPanel(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
      title: "Celeste",
      frameKey: "test"
    )
    XCTAssertEqual(panel.aspectRatio, .zero)
    XCTAssertTrue(panel.styleMask.contains(.resizable))
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertTrue(panel.collectionBehavior.contains(.stationary))
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    XCTAssertEqual(panel.contentMinSize.width, 180, accuracy: 0.1)
    XCTAssertEqual(panel.contentMinSize.height, 100, accuracy: 0.1)
    XCTAssertNotEqual(
      panel.contentMinSize.width / panel.contentMinSize.height,
      320.0 / 180.0,
      accuracy: 0.01
    )
  }

  private func samplePicture(display: String, origin: CGPoint) -> DeskPicture {
    DeskPicture(
      displayUUID: display,
      name: display,
      frame: CGRect(x: 0, y: 0, width: 800, height: 500),
      spaceLabel: "Desktop 1",
      spaceUUID: "space-\(display)",
      image: nil,
      isCurrent: true,
      displayOrigin: origin
    )
  }

  func testMenusCarryTheDockOptions() {
    let menu = NSApp.mainMenu
    let titles = menu?.items.flatMap { item in
      [item.title] + (item.submenu?.items.map(\.title) ?? [])
    }
    XCTAssertTrue(titles?.contains("Unified Window") == true)
    XCTAssertTrue(titles?.contains("One Window per Screen") == true)
    XCTAssertTrue(titles?.contains("Float on Top") == true)
    XCTAssertFalse(titles?.contains("Enter Full Screen") == true)
    XCTAssertFalse(titles?.contains("Exit Full Screen") == true)
    XCTAssertTrue(titles?.contains("About Celeste") == true)
    XCTAssertTrue(titles?.contains("Quit Celeste") == true)

    let windowMenu = menu?.item(withTitle: "Window")?.submenu
    XCTAssertTrue(windowMenu?.items.contains { $0.view is OpacitySliderView } == true)

    let dock = (NSApp.delegate as? AppDelegate)?.applicationDockMenu(NSApp)
    let dockTitles = dock?.items.map(\.title) ?? []
    XCTAssertTrue(dockTitles.contains("Unified Window"))
    XCTAssertTrue(dockTitles.contains("One Window per Screen"))
    XCTAssertTrue(dockTitles.contains("Float on Top"))
    XCTAssertTrue(dockTitles.contains("About Celeste"))
    XCTAssertFalse(dockTitles.contains("Quit Celeste"))
    XCTAssertFalse(dockTitles.contains("New Space"))
    XCTAssertFalse(dockTitles.contains("Enter Full Screen"))
    XCTAssertFalse(dockTitles.contains("NSMenuItem"))
    XCTAssertFalse(dock?.items.contains { $0.view != nil } == true)
  }

  func testRightClickMenuIncludesQuitAndTheDockMenuDoesNot() {
    let delegate = NSApp.delegate as! AppDelegate
    let menu = delegate.settingsMenu(includingQuit: true)
    let titles = menu.items.map(\.title)
    XCTAssertTrue(titles.contains("Unified Window"))
    XCTAssertTrue(titles.contains("One Window per Screen"))
    XCTAssertTrue(titles.contains("Float on Top"))
    XCTAssertTrue(titles.contains("About Celeste"))
    XCTAssertTrue(titles.contains("Quit Celeste"))
    XCTAssertTrue(menu.items.contains { $0.view is OpacitySliderView })
    let dock = delegate.applicationDockMenu(NSApp)
    XCTAssertFalse(dock?.items.map(\.title).contains("Quit Celeste") == true)
    XCTAssertNotNil(menu.item(withTitle: "Label Size"))
    XCTAssertNotNil(dock?.item(withTitle: "Label Size"))
  }

  func testRightClickMenuIncludesLabelSizeAndColor() {
    let delegate = NSApp.delegate as! AppDelegate
    let menu = delegate.settingsMenu(includingQuit: true)
    let size = menu.item(withTitle: "Label Size")?.submenu
    XCTAssertEqual(size?.items.map(\.title), ["Small", "Medium", "Large"])
    XCTAssertEqual(size?.items.filter { $0.state == .on }.count, 1)
    let color = menu.item(withTitle: "Background Color")?.submenu
    XCTAssertEqual(color?.items.map(\.title), ["White", "Black", "Gray", "Select Color…"])
    XCTAssertEqual(color?.items.filter { $0.state == .on }.count, 1)

    let dock = delegate.applicationDockMenu(NSApp)
    XCTAssertNotNil(dock?.item(withTitle: "Label Size")?.submenu)
    XCTAssertNotNil(dock?.item(withTitle: "Background Color")?.submenu)

    let windowMenu = NSApp.mainMenu?.item(withTitle: "Window")?.submenu
    XCTAssertNil(windowMenu?.item(withTitle: "Label Size"))
    XCTAssertNil(windowMenu?.item(withTitle: "Background Color"))
    XCTAssertNil(windowMenu?.item(withTitle: "Enter Full Screen"))
    XCTAssertEqual(windowMenu?.item(withTitle: "Opacity")?.title, "Opacity")
  }

  func testASpaceMenuRenamesAndClosesThatSpace() {
    let delegate = NSApp.delegate as! AppDelegate
    let picture = DeskPicture(
      displayUUID: "display",
      name: "Display",
      frame: CGRect(x: 0, y: 0, width: 800, height: 500),
      spaceLabel: "Desktop 2",
      spaceUUID: "space-2",
      image: nil,
      isCurrent: false
    )
    let menu = delegate.spaceMenu(for: picture)
    XCTAssertEqual(menu.items.map(\.title), ["Rename", "Close"])
    XCTAssertEqual(menu.item(withTitle: "Rename")?.representedObject as? String, "space-2")
    XCTAssertEqual(menu.item(withTitle: "Close")?.representedObject as? String, "space-2")

    let background = delegate.settingsMenu(includingQuit: true, newSpaceDisplayUUID: "display-a")
    XCTAssertEqual(background.items.first?.title, "New Space")
    XCTAssertEqual(
      background.item(withTitle: "New Space")?.representedObject as? String, "display-a")
    XCTAssertTrue(background.items.map(\.title).contains("Quit Celeste"))
    XCTAssertFalse(background.items.map(\.title).contains("Rename"))

    let dock = delegate.applicationDockMenu(NSApp)
    XCTAssertFalse(dock?.items.map(\.title).contains("New Space") == true)
    XCTAssertFalse(dock?.items.map(\.title).contains("NSMenuItem") == true)

    let close = NSMenuItem(
      title: "Close", action: #selector(AppDelegate.closeSpaceFromMenu(_:)), keyEquivalent: "")
    close.representedObject = "missing-space"
    XCTAssertFalse(delegate.validateMenuItem(close))
    let rename = NSMenuItem(
      title: "Rename", action: #selector(AppDelegate.renameSpaceFromMenu(_:)), keyEquivalent: "")
    rename.representedObject = ""
    XCTAssertFalse(delegate.validateMenuItem(rename))
    let unified = NSMenuItem(
      title: "Unified Window", action: #selector(AppDelegate.chooseUnified(_:)), keyEquivalent: "")
    XCTAssertTrue(delegate.validateMenuItem(unified))
  }

  func testAboutPanelDoesNotRepeatTheBuildNumber() {
    let options = aboutPanelOptions(shortVersion: "1.2.0 (23)", bundleVersion: "23")
    XCTAssertEqual(options[.applicationVersion] as? String, "1.2.0")
    XCTAssertEqual(options[.version] as? String, "23")

    let plain = aboutPanelOptions(shortVersion: "1.2.0", bundleVersion: "23")
    XCTAssertEqual(plain[.applicationVersion] as? String, "1.2.0")
    XCTAssertEqual(plain[.version] as? String, "23")
  }

  func testFloatOnTopMenuTogglesThePreference() {
    let delegate = NSApp.delegate as! AppDelegate
    let before = delegate.preferences.floatOnTop
    delegate.toggleFloat(nil)
    XCTAssertNotEqual(delegate.preferences.floatOnTop, before)
    delegate.toggleFloat(nil)
    XCTAssertEqual(delegate.preferences.floatOnTop, before)
  }

  func testFullScreenDropsTheBehaviorsThatBlockANewSpace() {
    let panel = ThumbnailPanel(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
      title: "Celeste",
      frameKey: "test"
    )
    panel.level = .floating
    panel.beginFullScreenTransition()
    XCTAssertFalse(panel.styleMask.contains(.utilityWindow))
    XCTAssertFalse(panel.styleMask.contains(.nonactivatingPanel))
    XCTAssertTrue(panel.canBecomeMain)
    XCTAssertEqual(panel.level, .normal)
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenPrimary))
    XCTAssertFalse(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertFalse(panel.collectionBehavior.contains(.stationary))
    XCTAssertEqual(boolFlag(panel, "canEnterFullScreenMode"), true)

    panel.restoreFloatingChrome()
    XCTAssertFalse(panel.canBecomeMain)
    XCTAssertTrue(panel.styleMask.contains(.utilityWindow))
    XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
    XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
    XCTAssertTrue(panel.collectionBehavior.contains(.stationary))
    XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    XCTAssertFalse(panel.collectionBehavior.contains(.fullScreenPrimary))
  }

  func testASpaceWithoutAPhotographShowsAQuestionMark() {
    XCTAssertEqual(
      emptySpaceTooltip(hasImage: false),
      "Switch to this Space to get the first screenshot"
    )
    XCTAssertNil(emptySpaceTooltip(hasImage: true))

    let view = ThumbnailView(frame: NSRect(x: 0, y: 0, width: 240, height: 150))
    view.appearance = NSAppearance(named: .aqua)
    view.pictures = [
      DeskPicture(
        displayUUID: "display",
        name: "Display",
        frame: CGRect(x: 0, y: 0, width: 1600, height: 900),
        spaceLabel: "Desktop 2",
        spaceUUID: "space",
        image: nil,
        isCurrent: true
      )
    ]
    let window = NSWindow(
      contentRect: view.frame,
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
      XCTFail("The thumbnail view did not cache a bitmap")
      return
    }
    view.cacheDisplay(in: view.bounds, to: rep)
    let background = rep.colorAt(x: 1, y: 1)
    var ink = 0
    var samples = 0
    for y in stride(from: 8, to: rep.pixelsHigh - 8, by: 2) {
      for x in stride(from: 8, to: rep.pixelsWide - 8, by: 2) {
        samples += 1
        guard let color = rep.colorAt(x: x, y: y), let background else { continue }
        if !sameColor(color, background) {
          ink += 1
        }
      }
    }
    let fraction = Double(ink) / Double(max(samples, 1))
    XCTAssertGreaterThan(fraction, 0.01)
    XCTAssertLessThan(fraction, 0.35)
  }
}

private func boolFlag(_ window: NSWindow, _ key: String) -> Bool {
  if let number = window.value(forKey: key) as? NSNumber { return number.boolValue }
  return window.value(forKey: key) as? Bool ?? false
}

private func sameColor(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
  guard let left = lhs.usingColorSpace(.sRGB), let right = rhs.usingColorSpace(.sRGB) else {
    return false
  }
  var lr: CGFloat = 0
  var lg: CGFloat = 0
  var lb: CGFloat = 0
  var la: CGFloat = 0
  var rr: CGFloat = 0
  var rg: CGFloat = 0
  var rb: CGFloat = 0
  var ra: CGFloat = 0
  left.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
  right.getRed(&rr, green: &rg, blue: &rb, alpha: &ra)
  return abs(lr - rr) < 0.04 && abs(lg - rg) < 0.04 && abs(lb - rb) < 0.04
}
