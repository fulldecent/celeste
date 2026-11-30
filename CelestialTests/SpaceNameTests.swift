import AppKit
import XCTest

@testable import Celestial

final class SpaceNameTests: XCTestCase {
  func testStoredNamesReplaceTheGeneratedCaption() {
    let desktop = ParsedSpace(uuid: "A", managedID: 1, type: 0)
    let second = ParsedSpace(uuid: "B", managedID: 2, type: 0)
    let snapshot = SpaceSnapshot(
      screens: [
        AttachedScreen(
          uuid: "D",
          isPrimary: true,
          name: "Built-in",
          frame: CGRect(x: 0, y: 0, width: 200, height: 100),
          scale: 2,
          displayID: 1
        )
      ],
      displays: [
        ParsedDisplay(
          identifier: "D",
          spaces: [desktop, second],
          current: second,
          label: "Desktop 2"
        )
      ]
    )
    let named = snapshot.deskPictures(image: { _, _ in nil }, names: ["b": "  Work \n"])
    XCTAssertEqual(named[0].spaceLabel, "Desktop 1")
    XCTAssertFalse(named[0].nameIsCustom)
    XCTAssertEqual(named[0].caption(includingName: true), "Built-in · Desktop 1")
    XCTAssertEqual(named[1].spaceLabel, "Work")
    XCTAssertTrue(named[1].nameIsCustom)
    XCTAssertEqual(named[1].caption(includingName: true), "Work")
    XCTAssertEqual(named[1].caption(includingName: false), "Work")

    let blank = snapshot.deskPictures(image: { _, _ in nil }, names: ["B": "  "])
    XCTAssertEqual(blank[1].spaceLabel, "Desktop 2")
    XCTAssertFalse(blank[1].nameIsCustom)
    XCTAssertEqual(blank[1].caption(includingName: true), "Built-in · Desktop 2")
  }

  func testSpaceNameCommitLeavesAnUnchangedCaptionAlone() {
    XCTAssertEqual(spaceNameCommit(edited: "  Desktop 1 ", original: "Desktop 1"), .unchanged)
    XCTAssertEqual(spaceNameCommit(edited: "Work", original: "Work"), .unchanged)
    XCTAssertEqual(spaceNameCommit(edited: "Work", original: "Desktop 1"), .set("Work"))
    XCTAssertEqual(
      spaceNameCommit(edited: "Hello\nthere", original: "Desktop 1"), .set("Hello there"))
    XCTAssertEqual(spaceNameCommit(edited: "  ", original: "Desktop 1"), .clear)
  }

  func testADoubleClickEditsAnyNamedSpace() {
    let current = DeskPicture(
      displayUUID: "D",
      name: "Built-in",
      frame: .zero,
      spaceLabel: "Desktop 1",
      spaceUUID: "SPACE-1",
      image: nil,
      isCurrent: true
    )
    var other = current
    other.isCurrent = false
    var unnamed = current
    unnamed.spaceUUID = ""
    XCTAssertEqual(editableSpaceUUID(clickCount: 2, picture: current), "SPACE-1")
    XCTAssertEqual(editableSpaceUUID(clickCount: 2, picture: other), "SPACE-1")
    XCTAssertNil(editableSpaceUUID(clickCount: 1, picture: current))
    XCTAssertNil(editableSpaceUUID(clickCount: 2, picture: unnamed))
  }

  func testSpaceNamesRoundTripThroughPreferences() {
    let suite = "CelestialTests.spaceNames.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    preferences.setSpaceName("  Work  ", for: "ABC")
    preferences.setSpaceName("Play", for: "OTHER")
    XCTAssertEqual(preferences.spaceNames["ABC"], "Work")
    XCTAssertEqual(preferences.spaceNames["OTHER"], "Play")
    preferences.setSpaceName("   ", for: "abc")
    XCTAssertNil(preferences.spaceNames["ABC"])
    XCTAssertEqual(preferences.spaceNames["OTHER"], "Play")
  }

  func testSpaceNamesLastNinetySixHoursAfterQuitAndDropDeletedSpaces() {
    let suite = "CelestialTests.spaceNames.lifetime.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    let saved = Date(timeIntervalSince1970: 1_700_000_000)
    preferences.setSpaceName("Work", for: "KEEP")
    preferences.setSpaceName("Gone", for: "DROP")
    preferences.noteSpaceNamesSaved(at: saved)

    preferences.expireSpaceNames(at: saved.addingTimeInterval(96 * 60 * 60))
    XCTAssertEqual(preferences.spaceNames["KEEP"], "Work")
    preferences.expireSpaceNames(at: saved.addingTimeInterval(96 * 60 * 60 + 1))
    XCTAssertTrue(preferences.spaceNames.isEmpty)

    preferences.setSpaceName("Work", for: "KEEP")
    preferences.setSpaceName("Gone", for: "DROP")
    preferences.retainSpaceNames(stillPresent: [])
    XCTAssertEqual(preferences.spaceNames["DROP"], "Gone")
    preferences.retainSpaceNames(stillPresent: ["keep"])
    XCTAssertEqual(preferences.spaceNames["KEEP"], "Work")
    XCTAssertNil(preferences.spaceNames["DROP"])
  }

  func testDoubleClickOnTheCurrentSpaceEditsTheCaption() throws {
    let panel = makePanel(current: true)
    let view = panel.thumbnailView
    view.includesDisplayName = true
    try sendDoubleClick(to: view, in: panel)
    let field = try XCTUnwrap(editableFields(in: view).first)
    XCTAssertEqual(field.stringValue, "Built-in · Desktop 1")
    let editor = try XCTUnwrap(field.superview)
    XCTAssertGreaterThan(editor.frame.width, 40)
    XCTAssertLessThan(editor.frame.midY, view.bounds.midY)
  }

  func testDoubleClickOnAnotherSpaceEditsAndDoesNotSwitch() throws {
    let panel = makePanel(current: false)
    let view = panel.thumbnailView
    var switched = false
    view.onSwitchSpace = { _, _ in switched = true }
    view.queueSpaceSwitch(displayUUID: "D", spaceUUID: "SPACE-1")
    try sendDoubleClick(to: view, in: panel)
    let field = try XCTUnwrap(editableFields(in: view).first)
    XCTAssertEqual(field.stringValue, "Built-in · Desktop 1")
    let stayed = expectation(description: "the queued switch does not run")
    stayed.isInverted = true
    view.onSwitchSpace = { _, _ in
      switched = true
      stayed.fulfill()
    }
    wait(for: [stayed], timeout: NSEvent.doubleClickInterval + 0.2)
    XCTAssertFalse(switched)
  }

  func testReturnKeepsANewNameAndEscapeDropsIt() throws {
    let panel = makePanel(current: true)
    let view = panel.thumbnailView
    var committed: (String, String)?
    view.onSpaceNameCommit = { committed = ($0, $1) }
    try sendDoubleClick(to: view, in: panel)
    let field = try XCTUnwrap(editableFields(in: view).first)
    setFieldText(field, "  Built-in · Desktop 1  ")
    _ = view.control(
      field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    let unchanged = expectation(description: "unchanged name is not stored")
    unchanged.isInverted = true
    view.onSpaceNameCommit = { _, _ in unchanged.fulfill() }
    wait(for: [unchanged], timeout: 0.5)
    XCTAssertNil(committed)
    XCTAssertTrue(editableFields(in: view).isEmpty)

    try sendDoubleClick(to: view, in: panel)
    let renamed = try XCTUnwrap(editableFields(in: view).first)
    setFieldText(renamed, "Work")
    let stored = expectation(description: "new name is stored")
    view.onSpaceNameCommit = { uuid, name in
      committed = (uuid, name)
      stored.fulfill()
    }
    _ = view.control(
      renamed, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    wait(for: [stored], timeout: 1)
    XCTAssertEqual(committed?.0, "SPACE-1")
    XCTAssertEqual(committed?.1, "Work")

    committed = nil
    try sendDoubleClick(to: view, in: panel)
    let cancelled = try XCTUnwrap(editableFields(in: view).first)
    setFieldText(cancelled, "Play")
    let dropped = expectation(description: "escape does not store")
    dropped.isInverted = true
    view.onSpaceNameCommit = { _, _ in dropped.fulfill() }
    _ = view.control(
      cancelled, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
    wait(for: [dropped], timeout: 0.5)
    XCTAssertNil(committed)
    XCTAssertTrue(editableFields(in: view).isEmpty)

    try sendDoubleClick(to: view, in: panel)
    let cleared = try XCTUnwrap(editableFields(in: view).first)
    setFieldText(cleared, "   ")
    let removed = expectation(description: "blank name clears")
    view.onSpaceNameCommit = { uuid, name in
      committed = (uuid, name)
      removed.fulfill()
    }
    _ = view.control(
      cleared, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    wait(for: [removed], timeout: 1)
    XCTAssertEqual(committed?.0, "SPACE-1")
    XCTAssertEqual(committed?.1, "")
  }

  private func setFieldText(_ field: NSTextField, _ text: String) {
    field.stringValue = text
    field.currentEditor()?.string = text
  }

  private func makePanel(current: Bool) -> ThumbnailPanel {
    let panel = ThumbnailPanel(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
      title: "Celeste",
      frameKey: "test"
    )
    panel.thumbnailView.pictures = [
      DeskPicture(
        displayUUID: "D",
        name: "Built-in",
        frame: CGRect(x: 0, y: 0, width: 200, height: 100),
        spaceLabel: "Desktop 1",
        spaceUUID: "SPACE-1",
        image: nil,
        isCurrent: current
      )
    ]
    return panel
  }

  private func sendDoubleClick(to view: ThumbnailView, in panel: ThumbnailPanel) throws {
    XCTAssertGreaterThan(view.bounds.width, 10)
    let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
    let location = view.convert(center, to: nil)
    let down = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: location,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: panel.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 2,
        pressure: 1
      ))
    view.mouseDown(with: down)
    let up = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: location,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: panel.windowNumber,
        context: nil,
        eventNumber: 2,
        clickCount: 2,
        pressure: 1
      ))
    view.mouseUp(with: up)
  }

  private func editableFields(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap { subview -> [NSTextField] in
      let nested = editableFields(in: subview)
      guard let field = subview as? NSTextField, field.isEditable else { return nested }
      return [field] + nested
    }
  }
}
