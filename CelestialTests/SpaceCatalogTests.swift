import XCTest

@testable import Celestial

final class SpaceCatalogTests: XCTestCase {
  func testParsesTheDictionaryObservedOnMacOS26() {
    let raw: [[String: Any]] = [
      [
        "Display Identifier": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
        "Spaces": [
          [
            "ManagedSpaceID": 3,
            "id64": 3,
            "type": 0,
            "uuid": "6DBD999E-4CDE-4C35-A01C-C70C6E56D46E",
          ]
        ],
        "Current Space": [
          "ManagedSpaceID": 3,
          "id64": 3,
          "type": 0,
          "uuid": "6DBD999E-4CDE-4C35-A01C-C70C6E56D46E",
        ],
      ]
    ]
    let parsed = parseManagedDisplaySpaces(raw)
    XCTAssertEqual(parsed.count, 1)
    XCTAssertEqual(parsed[0].identifier, "37D8832A-2D66-02CA-B9F7-8F30A301B230")
    XCTAssertEqual(parsed[0].current.managedID, 3)
    XCTAssertEqual(parsed[0].current.id64, 3)
    XCTAssertEqual(parsed[0].spaces[0].id64, 3)
    XCTAssertEqual(parsed[0].label, "Desktop 1")
  }

  func testCloseAndNewSpaceFollowTheDesktopCount() {
    let only = ParsedSpace(uuid: "A", managedID: 1, id64: 11, type: 0)
    let second = ParsedSpace(uuid: "B", managedID: 2, id64: 12, type: 0)
    let fullScreen = ParsedSpace(uuid: "F", managedID: 9, id64: 19, type: 4)
    let one = ParsedDisplay(identifier: "D", spaces: [only], current: only, label: "Desktop 1")
    XCTAssertFalse(canCloseSpace(only, on: one))
    let two = ParsedDisplay(
      identifier: "D", spaces: [only, fullScreen, second], current: second, label: "Desktop 2")
    XCTAssertTrue(canCloseSpace(second, on: two))
    XCTAssertFalse(canCloseSpace(fullScreen, on: two))
    XCTAssertTrue(canAddDesktop(desktopCount: 2))
    XCTAssertFalse(canAddDesktop(desktopCount: maximumUserDesktops))
  }

  func testCloseMatchesTheSpaceAfterTheListSettles() {
    XCTAssertEqual(
      removableDesktopIndex(uuid: "B", spaceUUIDs: ["A", "B"], axIdentifiers: ["A", "B"]),
      1
    )
    XCTAssertEqual(
      removableDesktopIndex(uuid: "B", spaceUUIDs: ["A", "B"], axIdentifiers: [nil, nil]),
      1
    )
    XCTAssertNil(removableDesktopIndex(uuid: "B", spaceUUIDs: ["A", "B"], axIdentifiers: [nil]))
    XCTAssertEqual(
      removableDesktopIndex(uuid: "B", spaceUUIDs: ["A", "B", "C"], axIdentifiers: ["B"]),
      0
    )
  }

  func testOneMissionControlRequestFinishesBeforeTheNextStarts() {
    var gate = SerialGate()
    XCTAssertTrue(gate.enter())
    XCTAssertFalse(gate.enter())
    XCTAssertTrue(gate.leave())
    XCTAssertFalse(gate.leave())
    XCTAssertTrue(gate.enter())
  }

  func testCloseStopsWhenTheDesktopBecomesTheLastOne() {
    let screen = AttachedScreen(
      uuid: "D", isPrimary: true, name: "Built-in",
      frame: CGRect(x: 0, y: 0, width: 200, height: 100), scale: 2, displayID: 1)
    let first = ParsedSpace(uuid: "A", managedID: 1, id64: 11, type: 0)
    let second = ParsedSpace(uuid: "B", managedID: 2, id64: 12, type: 0)
    let two = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(
          identifier: "D", spaces: [first, second], current: second, label: "Desktop 2")
      ]
    )
    XCTAssertEqual(closeDecision(uuid: "B", snapshot: two), .destroy(12))
    let one = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(identifier: "D", spaces: [second], current: second, label: "Desktop 1")
      ]
    )
    XCTAssertEqual(closeDecision(uuid: "B", snapshot: one), .stop)
    let unnamed = ParsedSpace(uuid: "B", managedID: 2, id64: 0, type: 0)
    let noID = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(
          identifier: "D", spaces: [first, unnamed], current: unnamed, label: "Desktop 2")
      ]
    )
    XCTAssertEqual(closeDecision(uuid: "B", snapshot: noID), .accessibilityOnly)
    XCTAssertFalse(shouldCloseMissionControl(openedByUs: true, stillOpen: false))
    XCTAssertFalse(shouldCloseMissionControl(openedByUs: false, stillOpen: true))
    XCTAssertTrue(shouldCloseMissionControl(openedByUs: true, stillOpen: true))
  }

  func testADifferentDisplayIsNotAStandIn() {
    XCTAssertEqual(
      missionControlDisplayIndex(requestedID: 2, axDisplayIDs: [1, 2], attachedIDs: [1, 2]),
      1
    )
    XCTAssertNil(
      missionControlDisplayIndex(requestedID: 2, axDisplayIDs: [1], attachedIDs: [1, 2])
    )
    XCTAssertEqual(
      missionControlDisplayIndex(requestedID: 7, axDisplayIDs: [nil], attachedIDs: [7]),
      0
    )
    XCTAssertNil(
      missionControlDisplayIndex(requestedID: 7, axDisplayIDs: [nil], attachedIDs: [7, 8])
    )
    XCTAssertNil(
      missionControlDisplayIndex(requestedID: 7, axDisplayIDs: [9], attachedIDs: [7])
    )
  }

  func testMenuValidationFollowsTheDesktopCount() {
    let screen = AttachedScreen(
      uuid: "D", isPrimary: true, name: "Built-in",
      frame: CGRect(x: 0, y: 0, width: 200, height: 100), scale: 2, displayID: 1)
    let only = ParsedSpace(uuid: "A", managedID: 1, type: 0)
    let alone = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(identifier: "D", spaces: [only], current: only, label: "Desktop 1")
      ]
    )
    XCTAssertFalse(spaceMenuActionIsEnabled(.close, uuid: "A", snapshot: alone))
    XCTAssertFalse(spaceMenuActionIsEnabled(.close, uuid: "missing", snapshot: alone))
    XCTAssertFalse(spaceMenuActionIsEnabled(.rename, uuid: "", snapshot: alone))
    XCTAssertTrue(spaceMenuActionIsEnabled(.rename, uuid: "A", snapshot: alone))
    XCTAssertTrue(spaceMenuActionIsEnabled(.newSpace, uuid: "D", snapshot: alone))

    let full = (0..<maximumUserDesktops).map {
      ParsedSpace(uuid: "S\($0)", managedID: Int64($0 + 1), type: 0)
    }
    let capped = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(identifier: "D", spaces: full, current: full[0], label: "Desktop 1")
      ]
    )
    XCTAssertFalse(spaceMenuActionIsEnabled(.newSpace, uuid: "D", snapshot: capped))
    XCTAssertTrue(spaceMenuActionIsEnabled(.close, uuid: "S1", snapshot: capped))
    XCTAssertFalse(
      spaceMenuActionIsEnabled(
        .close, uuid: "F",
        snapshot: SpaceSnapshot(
          screens: [screen],
          displays: [
            ParsedDisplay(
              identifier: "D",
              spaces: [only, ParsedSpace(uuid: "F", managedID: 9, type: 4), full[1]],
              current: only,
              label: "Desktop 1"
            )
          ]
        )))
  }

  func testDesktopNumbersSkipFullScreenSpaces() {
    let raw: [[String: Any]] = [
      [
        "Display Identifier": "MAIN-UUID",
        "Spaces": [
          ["uuid": "A", "ManagedSpaceID": NSNumber(value: 1), "type": NSNumber(value: 0)],
          ["uuid": "F", "ManagedSpaceID": NSNumber(value: 9), "type": NSNumber(value: 4)],
          ["uuid": "B", "ManagedSpaceID": NSNumber(value: 2), "type": NSNumber(value: 0)],
        ],
        "Current Space": [
          "uuid": "B", "ManagedSpaceID": NSNumber(value: 2), "type": NSNumber(value: 0),
        ],
      ]
    ]
    let parsed = parseManagedDisplaySpaces(raw)
    XCTAssertEqual(parsed[0].label, "Desktop 2")

    let fullScreen = parseManagedDisplaySpaces([
      [
        "Display Identifier": "MAIN-UUID",
        "Spaces": raw[0]["Spaces"] as Any,
        "Current Space": ["uuid": "F", "ManagedSpaceID": 9, "type": 4],
      ]
    ])
    XCTAssertEqual(fullScreen[0].label, "Full Screen")
  }

  func testLegacyMainIdentifierMatchesThePrimaryDisplay() {
    let screens = [
      (uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", isPrimary: false),
      (uuid: "11111111-2222-3333-4444-555555555555", isPrimary: true),
    ]
    XCTAssertEqual(screenIndex(forDisplayIdentifier: "Main", screens: screens), 1)
    XCTAssertEqual(
      screenIndex(forDisplayIdentifier: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", screens: screens),
      0
    )
    XCTAssertNil(screenIndex(forDisplayIdentifier: "missing", screens: screens))
  }

  func testADisplayMissingItsCurrentSpaceIsDropped() {
    let parsed = parseManagedDisplaySpaces([
      ["Display Identifier": "X", "Spaces": [["uuid": "A", "type": 0]]]
    ])
    XCTAssertTrue(parsed.isEmpty)
  }

  func testUnifiedLayoutKeepsDisplayArrangement() {
    let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let lower = CGRect(x: -187, y: 982, width: 1920, height: 1080)
    let upper = CGRect(x: -187, y: 2062, width: 1920, height: 1080)
    let union = unionFrame([builtIn, lower, upper])
    // The external displays start 187 points left of the built-in and extend to x = 1733.
    XCTAssertEqual(union.minX, -187, accuracy: 0.001)
    XCTAssertEqual(union.minY, 0, accuracy: 0.001)
    XCTAssertEqual(union.width, 1920, accuracy: 0.001)
    XCTAssertEqual(union.height, 3142, accuracy: 0.001)

  }

  func testEverySpaceIsACellAndANewSpaceSitsToTheRight() {
    let screen = AttachedScreen(
      uuid: "D",
      isPrimary: true,
      name: "Built-in",
      frame: CGRect(x: 0, y: 0, width: 200, height: 100),
      scale: 2,
      displayID: 1
    )
    let desktop = ParsedSpace(uuid: "A", managedID: 1, type: 0)
    let fullScreen = ParsedSpace(uuid: "F", managedID: 9, type: 4)
    let added = ParsedSpace(uuid: "B", managedID: 2, type: 0)
    let before = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(identifier: "D", spaces: [desktop], current: desktop, label: "Desktop 1")
      ]
    )
    let after = SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(
          identifier: "D",
          spaces: [desktop, fullScreen, added],
          current: added,
          label: "Desktop 2"
        )
      ]
    )
    XCTAssertEqual(before.signature, signatureReplacingCurrent(of: after, with: desktop))
    XCTAssertNotEqual(before.layoutSignature, after.layoutSignature)

    let pictures = after.deskPictures { _, _ in nil }
    XCTAssertEqual(pictures.map(\.spaceUUID), ["A", "F", "B"])
    XCTAssertEqual(pictures.map(\.spaceLabel), ["Desktop 1", "Full Screen", "Desktop 2"])
    XCTAssertEqual(pictures.map(\.isCurrent), [false, false, true])
    XCTAssertEqual(pictures[0].frame.minX, 0, accuracy: 0.001)
    XCTAssertEqual(pictures[1].frame.minX, 200, accuracy: 0.001)
    XCTAssertEqual(pictures[2].frame.minX, 400, accuracy: 0.001)
    XCTAssertEqual(pictures[0].frame.minY, pictures[2].frame.minY, accuracy: 0.001)
    let union = unionFrame(pictures.map(\.frame))
    XCTAssertEqual(union.width, 600, accuracy: 0.001)
    XCTAssertEqual(union.height, 100, accuracy: 0.001)
  }

  func testDisplaysStackAsRowsAndSpacesStayInTheirRow() {
    let lower = AttachedScreen(
      uuid: "L",
      isPrimary: true,
      name: "Built-in",
      frame: CGRect(x: 10, y: 0, width: 200, height: 100),
      scale: 2,
      displayID: 1
    )
    let upper = AttachedScreen(
      uuid: "U",
      isPrimary: false,
      name: "External",
      frame: CGRect(x: -20, y: 100, width: 300, height: 150),
      scale: 2,
      displayID: 2
    )
    let lowerSpaces = [
      ParsedSpace(uuid: "L1", managedID: 1, type: 0),
      ParsedSpace(uuid: "L2", managedID: 2, type: 0),
    ]
    let upperSpaces = [ParsedSpace(uuid: "U1", managedID: 3, type: 0)]
    let snapshot = SpaceSnapshot(
      screens: [upper, lower],
      displays: [
        ParsedDisplay(
          identifier: "L", spaces: lowerSpaces, current: lowerSpaces[0], label: "Desktop 1"),
        ParsedDisplay(
          identifier: "U", spaces: upperSpaces, current: upperSpaces[0], label: "Desktop 1"),
      ]
    )
    let pictures = snapshot.deskPictures { _, _ in nil }
    XCTAssertEqual(pictures.map(\.spaceUUID), ["L1", "L2", "U1"])
    XCTAssertEqual(pictures[0].frame.minX, 0, accuracy: 0.001)
    XCTAssertEqual(pictures[0].frame.minY, 0, accuracy: 0.001)
    XCTAssertEqual(pictures[0].frame.width, 200, accuracy: 0.001)
    XCTAssertEqual(pictures[1].frame.minX, 200, accuracy: 0.001)
    XCTAssertEqual(pictures[1].frame.minY, 0, accuracy: 0.001)
    XCTAssertFalse(pictures[1].isCurrent)
    XCTAssertEqual(pictures[1].spaceLabel, "Desktop 2")
    XCTAssertEqual(pictures[2].frame.minX, 0, accuracy: 0.001)
    XCTAssertEqual(pictures[2].frame.minY, 100, accuracy: 0.001)
    XCTAssertEqual(pictures[2].frame.width, 300, accuracy: 0.001)
    XCTAssertEqual(pictures[2].frame.height, 150, accuracy: 0.001)
    let union = unionFrame(pictures.map(\.frame))
    XCTAssertEqual(union.width, 400, accuracy: 0.001)
    XCTAssertEqual(union.height, 250, accuracy: 0.001)
  }

  /// `signature` names the current Space only. Adding a Space while staying
  /// put has to show up in `layoutSignature`, or the window never grows.
  private func signatureReplacingCurrent(of snapshot: SpaceSnapshot, with current: ParsedSpace)
    -> String
  {
    let display = snapshot.displays[0]
    let stayed = SpaceSnapshot(
      screens: snapshot.screens,
      displays: [
        ParsedDisplay(
          identifier: display.identifier,
          spaces: display.spaces,
          current: current,
          label: "Desktop 1"
        )
      ]
    )
    return stayed.signature
  }

  func testThumbnailLongEdgeIs960Pixels() {
    XCTAssertEqual(ScreenCapturer.thumbnailPixelSize(CGSize(width: 3024, height: 1964)).width, 960)
    XCTAssertEqual(ScreenCapturer.thumbnailPixelSize(CGSize(width: 3024, height: 1964)).height, 623)
    XCTAssertEqual(ScreenCapturer.thumbnailPixelSize(CGSize(width: 3840, height: 2160)).height, 540)
    XCTAssertEqual(ScreenCapturer.thumbnailPixelSize(CGSize(width: 100, height: 50)).width, 100)
  }
}
