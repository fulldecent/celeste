import XCTest

@testable import Celestial

final class SpaceSwitchTests: XCTestCase {
  func testAClickLandsOnTheSpaceUnderThePointer() {
    let pictures = [
      picture("A", x: 0, y: 0, width: 200, height: 100, current: true),
      picture("B", x: 200, y: 0, width: 200, height: 100, current: false),
    ]
    let view = CGSize(width: 800, height: 220)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 0.5)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertEqual(slots[0].width / slots[0].height, 2, accuracy: 0.02)
    XCTAssertEqual(
      pictureIndex(
        at: CGPoint(x: slots[0].midX, y: slots[0].midY), pictures: pictures, viewSize: view), 0)
    XCTAssertEqual(
      pictureIndex(
        at: CGPoint(x: slots[1].midX, y: slots[1].midY), pictures: pictures, viewSize: view), 1)
    let gap = CGPoint(
      x: slots[0].maxX + (slots[1].minX - slots[0].maxX) / 2,
      y: slots[0].midY
    )
    XCTAssertNil(pictureIndex(at: gap, pictures: pictures, viewSize: view))
    XCTAssertNil(
      pictureIndex(at: CGPoint(x: 2, y: view.height - 2), pictures: pictures, viewSize: view))
    XCTAssertEqual(
      displayUUID(at: CGPoint(x: 2, y: view.height - 2), pictures: pictures, viewSize: view), "D")
    XCTAssertEqual(
      displayUUID(at: gap, pictures: pictures, viewSize: view), "D")
  }

  func testAClickOnTheUpperRowHitsThatDisplay() {
    let pictures = [
      picture("L", display: "L", x: 0, y: 0, width: 200, height: 100, current: true),
      picture("U", display: "U", x: 0, y: 100, width: 300, height: 150, current: true),
    ]
    let view = CGSize(width: 800, height: 600)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertGreaterThan(slots[1].minY, slots[0].maxY)
    XCTAssertEqual(slots[0].width / slots[0].height, 2, accuracy: 0.02)
    XCTAssertEqual(slots[1].width / slots[1].height, 2, accuracy: 0.02)
    XCTAssertEqual(slots[1].width / slots[0].width, 1.5, accuracy: 0.02)
    XCTAssertEqual(
      pictureIndex(
        at: CGPoint(x: slots[0].midX, y: slots[0].midY), pictures: pictures, viewSize: view), 0)
    XCTAssertEqual(
      pictureIndex(
        at: CGPoint(x: slots[1].midX, y: slots[1].midY), pictures: pictures, viewSize: view), 1)
    let gap = slots[1].minY - slots[0].maxY
    XCTAssertGreaterThan(gap, 1)
    XCTAssertEqual(
      displayUUID(
        at: CGPoint(x: slots[0].midX, y: slots[0].maxY + gap * 0.25),
        pictures: pictures,
        viewSize: view
      ), "L")
    XCTAssertEqual(
      displayUUID(
        at: CGPoint(x: slots[1].midX, y: slots[1].minY - gap * 0.25),
        pictures: pictures,
        viewSize: view
      ), "U")
  }

  func testAWideWindowKeepsOneRow() {
    let pictures = (0..<3).map { index in
      picture(
        "S\(index)", x: CGFloat(index) * 160, y: 0, width: 160, height: 90, current: index == 0)
    }
    let view = CGSize(width: 900, height: 200)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 0.5)
    XCTAssertEqual(slots[1].minY, slots[2].minY, accuracy: 0.5)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertLessThan(slots[1].maxX, slots[2].minX)
    for slot in slots {
      XCTAssertEqual(slot.width / slot.height, 160.0 / 90.0, accuracy: 0.02)
      XCTAssertLessThan(slot.height, view.height * 0.92)
      assertInside(slot, view: view)
    }
  }

  func testATallWindowWrapsTheRowFromTheTop() {
    let pictures = (0..<3).map { index in
      picture(
        "S\(index)", x: CGFloat(index) * 160, y: 0, width: 160, height: 90, current: index == 0)
    }
    let view = CGSize(width: 200, height: 640)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertGreaterThan(slots[0].minY, slots[1].minY)
    XCTAssertGreaterThan(slots[1].minY, slots[2].minY)
    XCTAssertEqual(slots[0].minX, slots[1].minX, accuracy: 0.5)
    XCTAssertEqual(slots[1].minX, slots[2].minX, accuracy: 0.5)
    for slot in slots {
      XCTAssertEqual(slot.width / slot.height, 160.0 / 90.0, accuracy: 0.02)
      assertInside(slot, view: view)
    }
  }

  func testASquareWindowWrapsOntoTwoRows() {
    let pictures = (0..<3).map { index in
      picture(
        "S\(index)", x: CGFloat(index) * 160, y: 0, width: 160, height: 90, current: index == 0)
    }
    let view = CGSize(width: 500, height: 320)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 0.5)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertGreaterThan(slots[0].minY, slots[2].maxY)
    XCTAssertEqual(slots[0].minX, slots[2].minX, accuracy: 0.5)
    XCTAssertEqual(slots[0].width, slots[2].width, accuracy: 0.5)
    for slot in slots {
      XCTAssertEqual(slot.width / slot.height, 160.0 / 90.0, accuracy: 0.02)
      assertInside(slot, view: view)
    }
  }

  func testTwoDisplaysStayStackedAndShareAScale() {
    let pictures = [
      picture("L1", display: "L", x: 0, y: 0, width: 200, height: 100, current: true),
      picture("L2", display: "L", x: 200, y: 0, width: 200, height: 100, current: false),
      picture("U1", display: "U", x: 0, y: 100, width: 300, height: 150, current: true),
    ]
    let view = CGSize(width: 900, height: 560)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 0.5)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertGreaterThan(slots[2].minY, slots[0].maxY)
    XCTAssertEqual(slots[0].minX, slots[2].minX, accuracy: 0.5)
    XCTAssertEqual(slots[2].width / slots[0].width, 1.5, accuracy: 0.02)
    for slot in slots {
      assertInside(slot, view: view)
    }
  }

  func testStackedMonitorsGetAHorizontalLine() {
    let pictures = [
      picture("L1", display: "L", x: 0, y: 0, width: 200, height: 100, current: true),
      picture("U1", display: "U", x: 0, y: 100, width: 200, height: 100, current: true),
    ]
    let view = CGSize(width: 800, height: 500)
    let lines = displaySeparators(for: pictures, viewSize: view)
    XCTAssertEqual(lines.count, 1)
    XCTAssertFalse(lines[0].isVertical)
    XCTAssertEqual(lines[0].rect.minX, 0, accuracy: 0.5)
    XCTAssertEqual(lines[0].rect.maxX, view.width, accuracy: 0.5)
    let slots = pictureSlots(for: pictures, viewSize: view)
    XCTAssertGreaterThan(lines[0].rect.midY, slots[0].maxY)
    XCTAssertLessThan(lines[0].rect.midY, slots[1].minY)
  }

  func testSideBySideMonitorsGetAVerticalLine() {
    var left = picture("L1", display: "L", x: 0, y: 0, width: 200, height: 100, current: true)
    var right = picture("R1", display: "R", x: 0, y: 0, width: 200, height: 100, current: true)
    left.displayOrigin = CGPoint(x: 0, y: 0)
    right.displayOrigin = CGPoint(x: 1800, y: 0)
    let view = CGSize(width: 1000, height: 400)
    let slots = pictureSlots(for: [left, right], viewSize: view)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 1)
    let lines = displaySeparators(for: [left, right], viewSize: view)
    XCTAssertEqual(lines.count, 1)
    XCTAssertTrue(lines[0].isVertical)
    XCTAssertEqual(lines[0].rect.minY, 0, accuracy: 0.5)
    XCTAssertEqual(lines[0].rect.maxY, view.height, accuracy: 0.5)
    XCTAssertGreaterThan(lines[0].rect.minX, slots[0].maxX)
    XCTAssertLessThan(lines[0].rect.maxX, slots[1].minX)
  }

  func testAWideWindowPutsStackedDisplaysInARow() {
    var lower = picture("L", display: "L", x: 0, y: 0, width: 200, height: 100, current: true)
    var upper = picture("U", display: "U", x: 0, y: 100, width: 300, height: 150, current: true)
    lower.displayOrigin = CGPoint(x: 0, y: 0)
    upper.displayOrigin = CGPoint(x: 0, y: 900)
    let view = CGSize(width: 1000, height: 500)
    let slots = pictureSlots(for: [lower, upper], viewSize: view)
    XCTAssertLessThan(slots[0].maxX, slots[1].minX)
    XCTAssertEqual(slots[1].width / slots[0].width, 1.5, accuracy: 0.02)
    XCTAssertGreaterThan(slots[0].height, 188)
    for slot in slots {
      assertInside(slot, view: view)
    }
    let lines = displaySeparators(for: [lower, upper], viewSize: view)
    XCTAssertEqual(lines.count, 1)
    XCTAssertTrue(lines[0].isVertical)
    XCTAssertEqual(lines[0].rect.minY, 0, accuracy: 0.5)
    XCTAssertEqual(lines[0].rect.maxY, view.height, accuracy: 0.5)
  }

  func testATallWindowStacksDisplaysThatSitSideBySide() {
    var left = picture("L", display: "L", x: 0, y: 0, width: 200, height: 100, current: true)
    var right = picture("R", display: "R", x: 0, y: 0, width: 200, height: 100, current: true)
    left.displayOrigin = CGPoint(x: 0, y: 0)
    right.displayOrigin = CGPoint(x: 1920, y: 0)
    let view = CGSize(width: 400, height: 800)
    let slots = pictureSlots(for: [left, right], viewSize: view)
    XCTAssertGreaterThan(slots[1].minY, slots[0].maxY)
    XCTAssertEqual(slots[0].minX, slots[1].minX, accuracy: 0.5)
    for slot in slots {
      assertInside(slot, view: view)
    }
    let lines = displaySeparators(for: [left, right], viewSize: view)
    XCTAssertEqual(lines.count, 1)
    XCTAssertFalse(lines[0].isVertical)
    XCTAssertEqual(lines[0].rect.minX, 0, accuracy: 0.5)
    XCTAssertEqual(lines[0].rect.maxX, view.width, accuracy: 0.5)
    XCTAssertGreaterThan(lines[0].rect.midY, slots[0].maxY)
    XCTAssertLessThan(lines[0].rect.midY, slots[1].minY)
  }

  func testAWideWindowKeepsABusyDisplayBesideItsNeighbor() {
    let pictures =
      (0..<4).map { index in
        picture(
          "A\(index)", display: "A", x: CGFloat(index) * 200, y: 0, width: 200, height: 100,
          current: index == 0)
      } + [picture("B", display: "B", x: 0, y: 0, width: 200, height: 100, current: true)]
    let view = CGSize(width: 900, height: 400)
    let slots = pictureSlots(for: pictures, viewSize: view)
    let neighbor = slots[4]
    let groupMaxX = slots.prefix(4).map(\.maxX).max() ?? 0
    XCTAssertLessThan(groupMaxX, neighbor.minX)
    XCTAssertEqual(slots[0].minY, slots[1].minY, accuracy: 0.5)
    XCTAssertGreaterThan(slots[0].minY, slots[2].maxY)
    XCTAssertEqual(slots[0].minX, slots[2].minX, accuracy: 0.5)
    for slot in slots {
      assertInside(slot, view: view)
    }
  }

  func testOneMonitorHasNoSeparator() {
    let pictures = [
      picture("A", x: 0, y: 0, width: 200, height: 100, current: true),
      picture("B", x: 200, y: 0, width: 200, height: 100, current: false),
    ]
    XCTAssertTrue(
      displaySeparators(for: pictures, viewSize: CGSize(width: 800, height: 220)).isEmpty)
  }

  func testThePlanCountsAFullScreenSpaceInTheRow() {
    let desktop = ParsedSpace(uuid: "A", managedID: 1, type: 0)
    let fullScreen = ParsedSpace(uuid: "F", managedID: 9, type: 4)
    let next = ParsedSpace(uuid: "B", managedID: 2, type: 0)
    let snapshot = snapshot(spaces: [desktop, fullScreen, next], current: desktop)
    XCTAssertEqual(
      spaceSwitchPlan(snapshot: snapshot, displayUUID: "D", targetSpaceUUID: "B"),
      SpaceSwitchPlan(goToHigherIndex: true, steps: 2)
    )
    let onTheLast = snapshotReplacingCurrent(snapshot, with: next)
    XCTAssertEqual(
      spaceSwitchPlan(snapshot: onTheLast, displayUUID: "D", targetSpaceUUID: "A"),
      SpaceSwitchPlan(goToHigherIndex: false, steps: 2)
    )
    XCTAssertNil(spaceSwitchPlan(snapshot: snapshot, displayUUID: "D", targetSpaceUUID: "A"))
    XCTAssertNil(spaceSwitchPlan(snapshot: snapshot, displayUUID: "D", targetSpaceUUID: "missing"))
    XCTAssertNil(spaceSwitchPlan(snapshot: snapshot, displayUUID: "other", targetSpaceUUID: "B"))
  }

  func testQuartzMouseLocationCountsFromTheTopOfThePrimaryDisplay() {
    XCTAssertEqual(
      quartzMouseLocation(cocoa: CGPoint(x: 10, y: 100), primaryHeight: 900).y, 800, accuracy: 0.001
    )
    XCTAssertEqual(
      quartzMouseLocation(cocoa: CGPoint(x: 10, y: 1000), primaryHeight: 900).y, -100,
      accuracy: 0.001)
    XCTAssertEqual(
      quartzMouseLocation(cocoa: CGPoint(x: 10, y: 100), primaryHeight: 900).x, 10, accuracy: 0.001)
  }

  func testMacOS27SwipeTowardTheNextSpaceIsNegative() {
    XCTAssertEqual(dockSwipeProgress(goToHigherIndex: true, majorVersion: 27), -1)
    XCTAssertEqual(dockSwipeProgress(goToHigherIndex: false, majorVersion: 27), 1)
    XCTAssertEqual(dockSwipeProgress(goToHigherIndex: true, majorVersion: 15), 1)
    XCTAssertEqual(dockSwipeProgress(goToHigherIndex: false, majorVersion: 26), -1)
  }

  func testTheMacOS27QueueCarriesProgressAndVelocity() {
    let payload = iohidQueuePayload(
      DockSwipeSample(
        phase: 4,
        motion: 1,
        progress: -1,
        positionX: 0.1,
        positionY: 0,
        velocityX: -9999,
        velocityY: 0,
        swipeMask: 0,
        timestamp: 0x1122_3344_5566_7788
      ))
    XCTAssertEqual(payload.count, 96)
    XCTAssertEqual(payload[24], 2)
    XCTAssertEqual(payload[28], 40)
    XCTAssertEqual(payload[32], 23)
    XCTAssertEqual(int32(payload, at: 64), -65_536)
    XCTAssertEqual(payload[72], 9)
    XCTAssertEqual(payload[80], 1)
    XCTAssertEqual(int32(payload, at: 84), Int32(-9999 * 65_536))
  }

  func testABeganPhaseOmitsTheVelocityRecord() {
    let payload = iohidQueuePayload(
      DockSwipeSample(
        phase: 1,
        motion: 1,
        progress: -1,
        positionX: 0.1,
        positionY: 0,
        velocityX: 0,
        velocityY: 0,
        swipeMask: 0,
        timestamp: 1
      ))
    XCTAssertEqual(payload.count, 68)
    XCTAssertEqual(payload[24], 1)
  }

  func testThePayloadIsAppendedAsField4205() {
    let packed = appendingIOHIDPayload(to: Data([0, 0, 0, 2, 9]), payload: Data([7]))
    XCTAssertEqual(packed, Data([0, 0, 0, 2, 9, 0, 1, 16, 109, 7]))
    XCTAssertNil(appendingIOHIDPayload(to: Data([1, 0, 0, 2]), payload: Data([7])))
  }

  private func int32(_ data: Data, at offset: Int) -> Int32 {
    data.subdata(in: offset..<(offset + 4)).withUnsafeBytes { raw in
      raw.load(as: Int32.self)
    }
  }

  private func picture(
    _ uuid: String,
    display: String = "D",
    x: CGFloat,
    y: CGFloat,
    width: CGFloat,
    height: CGFloat,
    current: Bool
  ) -> DeskPicture {
    DeskPicture(
      displayUUID: display,
      name: "Built-in",
      frame: CGRect(x: x, y: y, width: width, height: height),
      spaceLabel: nil,
      spaceUUID: uuid,
      image: nil,
      isCurrent: current
    )
  }

  private func assertInside(_ slot: CGRect, view: CGSize) {
    XCTAssertGreaterThanOrEqual(slot.minX, -0.01)
    XCTAssertLessThanOrEqual(slot.maxX, view.width + 0.01)
    XCTAssertGreaterThanOrEqual(slot.minY, -0.01)
    XCTAssertLessThanOrEqual(slot.maxY, view.height + 0.01)
  }

  private func snapshot(spaces: [ParsedSpace], current: ParsedSpace) -> SpaceSnapshot {
    let screen = AttachedScreen(
      uuid: "D",
      isPrimary: true,
      name: "Built-in",
      frame: CGRect(x: 0, y: 0, width: 200, height: 100),
      scale: 2,
      displayID: 1
    )
    return SpaceSnapshot(
      screens: [screen],
      displays: [
        ParsedDisplay(identifier: "D", spaces: spaces, current: current, label: "Desktop 1")
      ]
    )
  }

  private func snapshotReplacingCurrent(_ snapshot: SpaceSnapshot, with current: ParsedSpace)
    -> SpaceSnapshot
  {
    let display = snapshot.displays[0]
    return SpaceSnapshot(
      screens: snapshot.screens,
      displays: [
        ParsedDisplay(
          identifier: display.identifier,
          spaces: display.spaces,
          current: current,
          label: display.label
        )
      ]
    )
  }
}
