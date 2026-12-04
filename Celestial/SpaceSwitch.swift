import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import os

/// One step of a Space switch, counted in Mission Control order.
struct SpaceSwitchPlan: Equatable {
  /// True moves toward the last Space in the row. False moves toward the first.
  var goToHigherIndex: Bool
  var steps: Int
}

/// The Space under a click, in the same slots the thumbnail draws.
func pictureIndex(at point: CGPoint, pictures: [DeskPicture], viewSize: CGSize) -> Int? {
  pictureSlots(for: pictures, viewSize: viewSize).firstIndex { $0.contains(point) }
}

/// The display that owns a point in the thumbnail, including the margin and the
/// gap around its cells. A point on a cell uses that cell. A point in the
/// padding uses the nearest group.
func displayUUID(at point: CGPoint, pictures: [DeskPicture], viewSize: CGSize) -> String? {
  let slots = pictureSlots(for: pictures, viewSize: viewSize)
  if let index = slots.firstIndex(where: { $0.contains(point) }), pictures.indices.contains(index) {
    return pictures[index].displayUUID
  }
  var order: [String] = []
  var groups: [String: (uuid: String, rect: CGRect)] = [:]
  for (picture, slot) in zip(pictures, slots) where slot.width > 1 && slot.height > 1 {
    let key = picture.displayUUID.lowercased()
    if let existing = groups[key] {
      groups[key] = (existing.uuid, existing.rect.union(slot))
    } else {
      order.append(key)
      groups[key] = (picture.displayUUID, slot)
    }
  }
  guard
    let nearest = order.min(by: { lhs, rhs in
      distance(point, to: groups[lhs]?.rect ?? .zero)
        < distance(point, to: groups[rhs]?.rect ?? .zero)
    })
  else { return nil }
  return groups[nearest]?.uuid
}

private func distance(_ point: CGPoint, to rect: CGRect) -> CGFloat {
  let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
  let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
  return hypot(dx, dy)
}

/// Cells for a window of any aspect ratio. Each cell keeps its display's
/// aspect ratio, and every display shares one scale so a larger display stays
/// larger. Spaces on one display use the column count that makes that scale
/// largest. The displays stack, or sit in a row, whichever of the two gives
/// the larger scale. The first Space of a display stays at the top left of
/// its group.
func pictureSlots(for pictures: [DeskPicture], viewSize: CGSize) -> [CGRect] {
  let groups = spaceGroups(in: pictures)
  guard !groups.isEmpty, viewSize.width > 1, viewSize.height > 1 else {
    return Array(repeating: .zero, count: pictures.count)
  }
  if let slots = slotsChoosingOrientation(
    count: pictures.count, groups: groups, viewSize: viewSize, spacing: slotSpacing(in: viewSize))
  {
    return slots
  }
  if let slots = slotsChoosingOrientation(
    count: pictures.count, groups: groups, viewSize: viewSize,
    spacing: SlotSpacing(padding: 0, gap: 0, groupGap: 0))
  {
    return slots
  }
  return Array(repeating: .zero, count: pictures.count)
}

/// The rule between two monitors. `isVertical` is a side-by-side arrangement.
struct DisplaySeparator: Equatable {
  var rect: CGRect
  var isVertical: Bool
}

/// One line between each pair of monitors, in the gap the layout left there.
/// A single monitor has none. The line runs across the whole window when one
/// group sits above the other, and from the top of the window to the bottom
/// when the groups sit beside each other.
func displaySeparators(for pictures: [DeskPicture], viewSize: CGSize) -> [DisplaySeparator] {
  let slots = pictureSlots(for: pictures, viewSize: viewSize)
  let bounds = displayGroupBounds(pictures: pictures, slots: slots)
  guard bounds.count > 1 else { return [] }
  let thickness: CGFloat = 2
  var lines: [DisplaySeparator] = []
  for pair in zip(bounds, bounds.dropFirst()) {
    let lower = pair.0
    let upper = pair.1
    let verticalGap = upper.minY - lower.maxY
    let horizontalGap = upper.minX - lower.maxX
    if horizontalGap > verticalGap, horizontalGap > 1 {
      let x = lower.maxX + horizontalGap / 2 - thickness / 2
      lines.append(
        DisplaySeparator(
          rect: CGRect(x: x, y: 0, width: thickness, height: viewSize.height),
          isVertical: true
        ))
    } else if verticalGap > 1 {
      let y = lower.maxY + verticalGap / 2 - thickness / 2
      lines.append(
        DisplaySeparator(
          rect: CGRect(x: 0, y: y, width: viewSize.width, height: thickness),
          isVertical: false
        ))
    }
  }
  return lines
}

private struct SpaceGroup {
  var indices: [Int]
  var cellSize: CGSize
}

private func spaceGroups(in pictures: [DeskPicture]) -> [SpaceGroup] {
  var groups: [SpaceGroup] = []
  for (index, picture) in pictures.enumerated() {
    if let existing = groups.lastIndex(where: { group in
      let uuid = pictures[group.indices[0]].displayUUID
      return uuid.caseInsensitiveCompare(picture.displayUUID) == .orderedSame
    }) {
      groups[existing].indices.append(index)
      continue
    }
    let size = picture.frame.size
    groups.append(
      SpaceGroup(
        indices: [index],
        cellSize: CGSize(
          width: size.width > 1 ? size.width : 16, height: size.height > 1 ? size.height : 10)
      ))
  }
  return groups
}

private struct SlotSpacing {
  var padding: CGFloat
  var gap: CGFloat
  var groupGap: CGFloat
}

/// Ten points of margin on a normal window, less when the window is small.
/// Cells in one monitor use the small gap. The gap between monitors is wider
/// so the separator line has a place to sit.
private func slotSpacing(in viewSize: CGSize) -> SlotSpacing {
  let padding = min(10, viewSize.width * 0.06, viewSize.height * 0.06)
  let gap = min(8, max(2, padding * 0.8))
  let groupGap = min(28, max(14, gap * 3))
  return SlotSpacing(padding: padding, gap: gap, groupGap: groupGap)
}

private struct OrientedLayout {
  var columns: [Int]
  var scale: CGFloat
  var sideBySide: Bool
}

/// Both arrangements are scored, and the larger scale wins. Equal scales
/// follow the window: a wider window sits the displays in a row.
private func slotsChoosingOrientation(
  count: Int,
  groups: [SpaceGroup],
  viewSize: CGSize,
  spacing: SlotSpacing
) -> [CGRect]? {
  let vertical = orientedLayout(
    groups: groups, viewSize: viewSize, spacing: spacing, sideBySide: false)
  let horizontal = orientedLayout(
    groups: groups, viewSize: viewSize, spacing: spacing, sideBySide: true)
  guard let choice = preferredLayout(vertical: vertical, horizontal: horizontal, viewSize: viewSize)
  else { return nil }
  return placedSlots(
    count: count,
    groups: groups,
    columns: choice.columns,
    scale: choice.scale,
    viewSize: viewSize,
    spacing: spacing,
    sideBySide: choice.sideBySide
  )
}

private func orientedLayout(
  groups: [SpaceGroup],
  viewSize: CGSize,
  spacing: SlotSpacing,
  sideBySide: Bool
) -> OrientedLayout? {
  let columns = columnCounts(
    for: groups, viewSize: viewSize, spacing: spacing, sideBySide: sideBySide)
  let scale = layoutScale(
    groups: groups, columns: columns, viewSize: viewSize, spacing: spacing, sideBySide: sideBySide)
  guard scale > 0 else { return nil }
  return OrientedLayout(columns: columns, scale: scale, sideBySide: sideBySide)
}

private func preferredLayout(
  vertical: OrientedLayout?,
  horizontal: OrientedLayout?,
  viewSize: CGSize
) -> OrientedLayout? {
  switch (vertical, horizontal) {
  case (nil, nil):
    return nil
  case (let only?, nil), (nil, let only?):
    return only
  case (let vertical?, let horizontal?):
    let basis = max(vertical.scale, horizontal.scale)
    if abs(vertical.scale - horizontal.scale) <= basis * 0.001 {
      return viewSize.width > viewSize.height ? horizontal : vertical
    }
    return horizontal.scale > vertical.scale ? horizontal : vertical
  }
}

/// Largest scale that fits. Stacked groups take as many columns as the width
/// allows, because more columns use less height. Groups in a row take as few
/// columns as the height allows, because fewer columns use less width. The
/// row count rounds up, so this searches instead of solving for the scale.
private func columnCounts(
  for groups: [SpaceGroup],
  viewSize: CGSize,
  spacing: SlotSpacing,
  sideBySide: Bool
) -> [Int] {
  guard !groups.isEmpty else { return [] }
  var low: CGFloat = 0
  var high: CGFloat = 64
  var best = Array(repeating: 1, count: groups.count)
  for _ in 0..<28 {
    let mid = (low + high) / 2
    if let columns = columnsFitting(
      scale: mid, groups: groups, viewSize: viewSize, spacing: spacing, sideBySide: sideBySide)
    {
      best = columns
      low = mid
    } else {
      high = mid
    }
  }
  return best
}

private func columnsFitting(
  scale: CGFloat,
  groups: [SpaceGroup],
  viewSize: CGSize,
  spacing: SlotSpacing,
  sideBySide: Bool
) -> [Int]? {
  let innerWidth = viewSize.width - spacing.padding * 2
  let innerHeight = viewSize.height - spacing.padding * 2
  guard innerWidth > 1, innerHeight > 1, scale > 0 else { return nil }
  if sideBySide {
    return columnsFittingSideBySide(
      scale: scale, groups: groups, innerWidth: innerWidth, innerHeight: innerHeight,
      spacing: spacing)
  }
  var columns: [Int] = []
  var height = CGFloat(max(0, groups.count - 1)) * spacing.groupGap
  for group in groups {
    guard
      let fitted = fittedBlock(
        group: group, scale: scale, limit: innerWidth, spacing: spacing, limitIsWidth: true)
    else { return nil }
    height += fitted.extent
    columns.append(fitted.columns)
  }
  guard height <= innerHeight + 0.5 else { return nil }
  return columns
}

/// Each group uses the fewest columns that are still no taller than the
/// window. Fewer columns are narrower, and the groups share the width.
private func columnsFittingSideBySide(
  scale: CGFloat,
  groups: [SpaceGroup],
  innerWidth: CGFloat,
  innerHeight: CGFloat,
  spacing: SlotSpacing
) -> [Int]? {
  var width = CGFloat(max(0, groups.count - 1)) * spacing.groupGap
  var columns: [Int] = []
  for group in groups {
    guard
      let fitted = narrowestSideBySideBlock(
        group: group, scale: scale, maxWidth: innerWidth, maxHeight: innerHeight, spacing: spacing)
    else { return nil }
    width += fitted.width
    columns.append(fitted.columns)
  }
  guard width <= innerWidth + 0.5 else { return nil }
  return columns
}

private func narrowestSideBySideBlock(
  group: SpaceGroup,
  scale: CGFloat,
  maxWidth: CGFloat,
  maxHeight: CGFloat,
  spacing: SlotSpacing
) -> (columns: Int, width: CGFloat)? {
  guard group.cellSize.width > 0, group.cellSize.height > 0, scale > 0 else { return nil }
  let count = max(group.indices.count, 1)
  let cellWidth = group.cellSize.width * scale
  let cellHeight = group.cellSize.height * scale
  for columnCount in 1...count {
    let rows = Int(ceil(Double(count) / Double(columnCount)))
    let width = CGFloat(columnCount) * cellWidth + CGFloat(max(0, columnCount - 1)) * spacing.gap
    let height = CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * spacing.gap
    if width <= maxWidth + 0.5, height <= maxHeight + 0.5 {
      return (columnCount, width)
    }
  }
  return nil
}

/// `used` is the size along the limited axis. `extent` is the size along the other axis.
private func fittedBlock(
  group: SpaceGroup,
  scale: CGFloat,
  limit: CGFloat,
  spacing: SlotSpacing,
  limitIsWidth: Bool
) -> (columns: Int, used: CGFloat, extent: CGFloat)? {
  guard group.cellSize.width > 0, group.cellSize.height > 0 else { return nil }
  let count = max(group.indices.count, 1)
  let cellWidth = group.cellSize.width * scale
  let cellHeight = group.cellSize.height * scale
  guard cellWidth <= limit else { return nil }
  let fitted = Int(floor((limit + spacing.gap) / (cellWidth + spacing.gap)))
  let columnCount = min(count, max(1, fitted))
  let rows = Int(ceil(Double(count) / Double(columnCount)))
  let used = CGFloat(columnCount) * cellWidth + CGFloat(max(0, columnCount - 1)) * spacing.gap
  let extent = CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * spacing.gap
  guard limitIsWidth else { return (columnCount, used, extent) }
  return (columnCount, used, extent)
}

private func layoutScale(
  groups: [SpaceGroup],
  columns: [Int],
  viewSize: CGSize,
  spacing: SlotSpacing,
  sideBySide: Bool
) -> CGFloat {
  let innerWidth = viewSize.width - spacing.padding * 2
  let innerHeight = viewSize.height - spacing.padding * 2
  guard innerWidth > 1, innerHeight > 1 else { return 0 }
  if sideBySide {
    return layoutScaleSideBySide(
      groups: groups, columns: columns, innerWidth: innerWidth, innerHeight: innerHeight,
      spacing: spacing)
  }
  var widthLimit = CGFloat.greatestFiniteMagnitude
  var heightBudget = innerHeight - CGFloat(max(0, groups.count - 1)) * spacing.groupGap
  var heightUnits: CGFloat = 0
  for (group, columnCount) in zip(groups, columns) {
    let columnsInRow = max(columnCount, 1)
    let rows = Int(ceil(Double(group.indices.count) / Double(columnsInRow)))
    guard group.cellSize.width > 0, group.cellSize.height > 0 else { return 0 }
    let fixedWidth = CGFloat(columnsInRow - 1) * spacing.gap
    guard innerWidth > fixedWidth else { return 0 }
    widthLimit = min(
      widthLimit,
      (innerWidth - fixedWidth) / (CGFloat(columnsInRow) * group.cellSize.width))
    heightBudget -= CGFloat(max(0, rows - 1)) * spacing.gap
    heightUnits += CGFloat(rows) * group.cellSize.height
  }
  guard widthLimit > 0, heightUnits > 0, heightBudget > 0 else { return 0 }
  return min(widthLimit, heightBudget / heightUnits)
}

private func layoutScaleSideBySide(
  groups: [SpaceGroup],
  columns: [Int],
  innerWidth: CGFloat,
  innerHeight: CGFloat,
  spacing: SlotSpacing
) -> CGFloat {
  var heightLimit = CGFloat.greatestFiniteMagnitude
  var widthBudget = innerWidth - CGFloat(max(0, groups.count - 1)) * spacing.groupGap
  var widthUnits: CGFloat = 0
  for (group, columnCount) in zip(groups, columns) {
    let columnsInRow = max(columnCount, 1)
    let rows = Int(ceil(Double(group.indices.count) / Double(columnsInRow)))
    guard group.cellSize.width > 0, group.cellSize.height > 0 else { return 0 }
    let fixedHeight = CGFloat(rows - 1) * spacing.gap
    guard innerHeight > fixedHeight else { return 0 }
    heightLimit = min(
      heightLimit,
      (innerHeight - fixedHeight) / (CGFloat(rows) * group.cellSize.height))
    widthBudget -= CGFloat(max(0, columnsInRow - 1)) * spacing.gap
    widthUnits += CGFloat(columnsInRow) * group.cellSize.width
  }
  guard heightLimit > 0, widthUnits > 0, widthBudget > 0 else { return 0 }
  return min(heightLimit, widthBudget / widthUnits)
}

private struct PlacedBlock {
  var width: CGFloat
  var height: CGFloat
  var cell: CGSize
  var rows: Int
  var columns: Int
}

private func placedSlots(
  count: Int,
  groups: [SpaceGroup],
  columns: [Int],
  scale: CGFloat,
  viewSize: CGSize,
  spacing: SlotSpacing,
  sideBySide: Bool
) -> [CGRect] {
  let gap = spacing.gap
  let blocks: [PlacedBlock] = zip(groups, columns).map { group, columnCount in
    let columnsInRow = max(columnCount, 1)
    let rows = Int(ceil(Double(group.indices.count) / Double(columnsInRow)))
    let cell = CGSize(width: group.cellSize.width * scale, height: group.cellSize.height * scale)
    return PlacedBlock(
      width: CGFloat(columnsInRow) * cell.width + CGFloat(max(0, columnsInRow - 1)) * gap,
      height: CGFloat(rows) * cell.height + CGFloat(max(0, rows - 1)) * gap,
      cell: cell,
      rows: rows,
      columns: columnsInRow
    )
  }
  var slots = Array(repeating: CGRect.zero, count: count)
  if sideBySide {
    let contentWidth =
      blocks.reduce(CGFloat(0)) { $0 + $1.width } + CGFloat(max(0, blocks.count - 1))
      * spacing.groupGap
    let contentHeight = blocks.map(\.height).max() ?? 0
    var x = (viewSize.width - contentWidth) / 2
    let originY = (viewSize.height - contentHeight) / 2
    for (offset, group) in groups.enumerated() {
      let block = blocks[offset]
      place(
        group: group, block: block, originX: x,
        originY: originY + (contentHeight - block.height) / 2, gap: gap, into: &slots)
      x += block.width + spacing.groupGap
    }
    return slots
  }
  let contentWidth = blocks.map(\.width).max() ?? 0
  let contentHeight =
    blocks.reduce(CGFloat(0)) { $0 + $1.height } + CGFloat(max(0, blocks.count - 1))
    * spacing.groupGap
  let originX = (viewSize.width - contentWidth) / 2
  var y = (viewSize.height - contentHeight) / 2
  for (offset, group) in groups.enumerated() {
    let block = blocks[offset]
    place(group: group, block: block, originX: originX, originY: y, gap: gap, into: &slots)
    y += block.height + spacing.groupGap
  }
  return slots
}

private func place(
  group: SpaceGroup,
  block: PlacedBlock,
  originX: CGFloat,
  originY: CGFloat,
  gap: CGFloat,
  into slots: inout [CGRect]
) {
  var remaining = group.indices
  for row in 0..<block.rows {
    let take = min(block.columns, remaining.count)
    let rowIndices = Array(remaining.prefix(take))
    remaining.removeFirst(take)
    var x = originX
    let rowY = originY + CGFloat(block.rows - 1 - row) * (block.cell.height + gap)
    for index in rowIndices {
      slots[index] = CGRect(x: x, y: rowY, width: block.cell.width, height: block.cell.height)
      x += block.cell.width + gap
    }
  }
}

private func displayGroupBounds(pictures: [DeskPicture], slots: [CGRect]) -> [CGRect] {
  var order: [String] = []
  var rects: [String: CGRect] = [:]
  for (picture, slot) in zip(pictures, slots) where slot.width > 0 && slot.height > 0 {
    let key = picture.displayUUID.lowercased()
    if let existing = rects[key] {
      rects[key] = existing.union(slot)
    } else {
      order.append(key)
      rects[key] = slot
    }
  }
  return order.compactMap { rects[$0] }
}

/// `CGWarpMouseCursorPosition` counts from the top left of the primary display.
/// `NSEvent.mouseLocation` counts from the bottom left.
func quartzMouseLocation(cocoa point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
  CGPoint(x: point.x, y: primaryHeight - point.y)
}

/// On macOS 27 a swipe toward the next Space in the row carries negative progress.
/// Earlier systems carry positive progress for that same direction.
func dockSwipeProgress(goToHigherIndex: Bool, majorVersion: Int) -> Double {
  let towardNext = majorVersion >= 27 ? -1.0 : 1.0
  return goToHigherIndex ? towardNext : -towardNext
}

func spaceSwitchPlan(snapshot: SpaceSnapshot, displayUUID: String, targetSpaceUUID: String)
  -> SpaceSwitchPlan?
{
  guard let display = managedDisplay(in: snapshot, displayUUID: displayUUID),
    let currentIndex = display.spaces.firstIndex(where: { $0.uuid == display.current.uuid }),
    let targetIndex = display.spaces.firstIndex(where: { $0.uuid == targetSpaceUUID }),
    currentIndex != targetIndex
  else {
    return nil
  }
  return SpaceSwitchPlan(
    goToHigherIndex: targetIndex > currentIndex,
    steps: abs(targetIndex - currentIndex)
  )
}

/// Fields copied off a Dock-swipe event before they are packed into the IOHID queue.
struct DockSwipeSample {
  var phase: Int64
  var motion: Int64
  var progress: Double
  var positionX: Double
  var positionY: Double
  var velocityX: Double
  var velocityY: Double
  var swipeMask: Int64
  var timestamp: UInt64
}

/// The queue element macOS 27 expects on `CGEvent` field 4205.
/// The sizes match the packed records in the Dock's own swipe.
func iohidQueuePayload(_ sample: DockSwipeSample) -> Data {
  let includeVelocity = sample.velocityX != 0 || sample.velocityY != 0 || sample.phase == 4
  var data = Data()
  appendLE(sample.timestamp, to: &data)
  appendLE(UInt64(0), to: &data)
  appendLE(UInt32(0), to: &data)
  appendLE(UInt32(0), to: &data)
  appendLE(UInt32(includeVelocity ? 2 : 1), to: &data)

  appendLE(UInt32(40), to: &data)
  appendLE(UInt32(23), to: &data)
  appendLE(UInt32(UInt32(sample.phase) & 0xFF) << 24, to: &data)
  data.append(contentsOf: [0, 0, 0, 0])
  appendLE(fixed1616(sample.positionX), to: &data)
  appendLE(fixed1616(sample.positionY), to: &data)
  appendLE(Int32(0), to: &data)
  appendLE(UInt32(bitPattern: Int32(truncatingIfNeeded: sample.swipeMask)), to: &data)
  appendLE(UInt16(truncatingIfNeeded: sample.motion), to: &data)
  appendLE(UInt16(3), to: &data)
  appendLE(fixed1616(sample.progress), to: &data)

  if includeVelocity {
    appendLE(UInt32(28), to: &data)
    appendLE(UInt32(9), to: &data)
    appendLE(UInt32(0), to: &data)
    data.append(contentsOf: [1, 0, 0, 0])
    appendLE(fixed1616(sample.velocityX), to: &data)
    appendLE(fixed1616(sample.velocityY), to: &data)
    appendLE(Int32(0), to: &data)
  }
  return data
}

/// Appends the payload the way `CGEventCreateFromData` reads an extra field.
/// The serialized event starts with the bytes `0, 0, 0, 2`. Anything else is
/// a format this packer does not know.
func appendingIOHIDPayload(to serialized: Data, payload: Data) -> Data? {
  guard serialized.count >= 4, serialized.starts(with: [0, 0, 0, 2]) else { return nil }
  guard payload.count <= Int(UInt16.max) else { return nil }
  var combined = serialized
  combined.append(UInt8((payload.count >> 8) & 0xFF))
  combined.append(UInt8(payload.count & 0xFF))
  combined.append(UInt8((4_205 >> 8) & 0xFF))
  combined.append(UInt8(4_205 & 0xFF))
  combined.append(payload)
  return combined
}

/// Switches a display to a Space by posting the Dock's trackpad swipe.
///
/// `SLSManagedDisplaySetCurrentSpace` is the call that looks like the right
/// tool. On macOS 27.2 it updates the current Space id and leaves the windows
/// on the desktop that was already showing. The swipe is the gesture Mission
/// Control already handles, so the desktop actually moves. One swipe moves
/// one Space. A click several cells away repeats it until the row lands.
enum SpaceSwitch {
  private static let log = Logger(subsystem: "com.williamentriken.celeste", category: "space")
  private static var generation = 0
  private static var pending: [DispatchWorkItem] = []
  private static var savedCursor: NSPoint?
  private static var warpCenter: NSPoint?

  static func activate(displayUUID: String, spaceUUID: String) {
    guard !spaceUUID.isEmpty else { return }
    guard AXIsProcessTrusted() else {
      _ = promptForControl()
      log.error("Accessibility permission is required to switch Spaces")
      return
    }
    let snapshot = SpaceMonitor.snapshot()
    guard
      let plan = spaceSwitchPlan(
        snapshot: snapshot, displayUUID: displayUUID, targetSpaceUUID: spaceUUID)
    else {
      return
    }
    // A second click can arrive while the pointer is still on the display
    // the first click warped to. Finish that request first so its saved
    // position is restored, then this request records its own.
    finish(token: generation)
    generation += 1
    let token = generation
    savedCursor = nil
    warpCenter = nil
    let budget = plan.steps + 3
    switch cursor(forDisplayUUID: displayUUID) {
    case .missing:
      log.error("No display for \(displayUUID, privacy: .public)")
      return
    case .alreadyThere:
      advance(
        token: token, displayUUID: displayUUID, targetSpaceUUID: spaceUUID, attemptsLeft: budget)
    case .moved(let saved, let center):
      savedCursor = saved
      warpCenter = center
      after(0.05, token: token) {
        advance(
          token: token, displayUUID: displayUUID, targetSpaceUUID: spaceUUID, attemptsLeft: budget)
      }
    }
  }

  private static func advance(
    token: Int, displayUUID: String, targetSpaceUUID: String, attemptsLeft: Int
  ) {
    guard token == generation, attemptsLeft > 0 else {
      finish(token: token)
      return
    }
    let snapshot = SpaceMonitor.snapshot()
    guard
      let plan = spaceSwitchPlan(
        snapshot: snapshot, displayUUID: displayUUID, targetSpaceUUID: targetSpaceUUID),
      let previous = managedDisplay(in: snapshot, displayUUID: displayUUID)?.current.uuid
    else {
      finish(token: token)
      return
    }
    DockSwipe.post(goToHigherIndex: plan.goToHigherIndex)
    poll(
      token: token,
      displayUUID: displayUUID,
      previousUUID: previous,
      targetSpaceUUID: targetSpaceUUID,
      attemptsLeft: attemptsLeft - 1,
      started: Date()
    )
  }

  private static func poll(
    token: Int,
    displayUUID: String,
    previousUUID: String,
    targetSpaceUUID: String,
    attemptsLeft: Int,
    started: Date
  ) {
    guard token == generation else { return }
    let snapshot = SpaceMonitor.snapshot()
    let current = managedDisplay(in: snapshot, displayUUID: displayUUID)?.current.uuid
    if current == targetSpaceUUID {
      finish(token: token)
      return
    }
    if let current, current != previousUUID {
      after(0.25, token: token) {
        advance(
          token: token, displayUUID: displayUUID, targetSpaceUUID: targetSpaceUUID,
          attemptsLeft: attemptsLeft)
      }
      return
    }
    if Date().timeIntervalSince(started) >= 1.2 {
      advance(
        token: token, displayUUID: displayUUID, targetSpaceUUID: targetSpaceUUID,
        attemptsLeft: attemptsLeft)
      return
    }
    after(0.08, token: token) {
      poll(
        token: token,
        displayUUID: displayUUID,
        previousUUID: previousUUID,
        targetSpaceUUID: targetSpaceUUID,
        attemptsLeft: attemptsLeft,
        started: started
      )
    }
  }

  private static func finish(token: Int) {
    guard token == generation else { return }
    if let saved = savedCursor, let center = warpCenter {
      let mouse = NSEvent.mouseLocation
      if hypot(mouse.x - center.x, mouse.y - center.y) < 80 {
        warpCursor(to: saved)
      }
    }
    savedCursor = nil
    warpCenter = nil
    cancelPending()
    generation += 1
  }

  private enum CursorPlacement {
    case alreadyThere
    case moved(saved: NSPoint, center: NSPoint)
    case missing
  }

  /// The swipe lands on the display under the pointer. A cell for another
  /// display moves the pointer there, and `finish` puts it back.
  private static func cursor(forDisplayUUID displayUUID: String) -> CursorPlacement {
    guard let screen = SpaceMonitor.screen(forDisplayUUID: displayUUID) else { return .missing }
    let mouse = NSEvent.mouseLocation
    if screen.frame.contains(mouse) { return .alreadyThere }
    let saved = mouse
    let center = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
    warpCursor(to: center)
    return .moved(saved: saved, center: center)
  }

  private static func warpCursor(to cocoa: NSPoint) {
    let height =
      NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
      ?? NSScreen.main?.frame.height
      ?? 0
    let quartz = quartzMouseLocation(cocoa: cocoa, primaryHeight: height)
    CGAssociateMouseAndMouseCursorPosition(0)
    CGWarpMouseCursorPosition(quartz)
    CGAssociateMouseAndMouseCursorPosition(1)
  }

  /// Shows the system prompt for controlling the Mac. True when it is already allowed.
  static func promptForControl() -> Bool {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    let options = [key: true] as CFDictionary
    return AXIsProcessTrustedWithOptions(options)
  }

  private static func after(_ delay: TimeInterval, token: Int, _ body: @escaping () -> Void) {
    let item = DispatchWorkItem {
      guard token == generation else { return }
      body()
    }
    pending.append(item)
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
  }

  private static func cancelPending() {
    pending.forEach { $0.cancel() }
    pending.removeAll()
  }
}

private func managedDisplay(in snapshot: SpaceSnapshot, displayUUID: String) -> ParsedDisplay? {
  guard
    let screen = snapshot.screens.first(where: {
      $0.uuid.caseInsensitiveCompare(displayUUID) == .orderedSame
    })
  else {
    return nil
  }
  let refs = [(uuid: screen.uuid, isPrimary: screen.isPrimary)]
  return snapshot.displays.first {
    screenIndex(forDisplayIdentifier: $0.identifier, screens: refs) != nil
  }
}

private func fixed1616(_ value: Double) -> Int32 {
  let fixed = Int32(value * 65_536)
  if fixed == 0, value != 0 { return value > 0 ? 1 : -1 }
  return fixed
}

private func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
  var little = value.littleEndian
  withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
}

@_silgen_name("CGEventCreateData")
private func CGEventCreateData(_ allocator: CFAllocator?, _ event: CGEvent?) -> Unmanaged<CFData>?

@_silgen_name("CGEventCreateFromData")
private func CGEventCreateFromData(_ allocator: CFAllocator?, _ data: CFData?) -> Unmanaged<
  CGEvent
>?

/// Posts one horizontal Dock swipe. macOS 27 rejects the event unless it
/// carries the IOHID queue. Earlier systems take the Dock fields alone.
private enum DockSwipe {
  private static let log = Logger(subsystem: "com.williamentriken.celeste", category: "space")

  private enum Field {
    static let eventType = CGEventField(rawValue: 55)!
    static let hidType = CGEventField(rawValue: 110)!
    static let scrollY = CGEventField(rawValue: 119)!
    static let motion = CGEventField(rawValue: 123)!
    static let progress = CGEventField(rawValue: 124)!
    static let positionX = CGEventField(rawValue: 125)!
    static let velocityX = CGEventField(rawValue: 129)!
    static let velocityY = CGEventField(rawValue: 130)!
    static let phase = CGEventField(rawValue: 132)!
    static let phaseAlias = CGEventField(rawValue: 134)!
    static let flagBits = CGEventField(rawValue: 135)!
    static let zoomDeltaY = CGEventField(rawValue: 138)!
    static let zoomDeltaX = CGEventField(rawValue: 139)!
    static let sourceProcessAlias = CGEventField(rawValue: 169)!
  }

  private enum EventType {
    static let gesture: Int64 = 29
    static let dockControl: Int64 = 30
  }

  private enum Phase {
    static let began: Int64 = 1
    static let changed: Int64 = 2
    static let ended: Int64 = 4
  }

  static func post(goToHigherIndex: Bool) {
    if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
      postAugmented(goToHigherIndex: goToHigherIndex)
    } else {
      postLegacy(goToHigherIndex: goToHigherIndex)
    }
  }

  private static func postAugmented(goToHigherIndex: Bool) {
    let phases = [Phase.began, Phase.changed, Phase.ended]
    for phase in phases {
      guard let dock = augmentedDock(phase: phase, goToHigherIndex: goToHigherIndex) else {
        log.error("Dock swipe could not be packed")
        return
      }
      postPair(dock)
    }
  }

  private static func augmentedDock(phase: Int64, goToHigherIndex: Bool) -> CGEvent? {
    guard let event = CGEvent(source: nil) else { return nil }
    let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    let progress = dockSwipeProgress(goToHigherIndex: goToHigherIndex, majorVersion: major)
    event.setIntegerValueField(Field.eventType, value: EventType.dockControl)
    event.setIntegerValueField(Field.hidType, value: 23)
    event.setIntegerValueField(Field.phase, value: phase)
    event.setDoubleValueField(Field.progress, value: progress)
    event.setIntegerValueField(Field.motion, value: 1)
    event.setIntegerValueField(Field.phaseAlias, value: phase)
    event.setDoubleValueField(Field.zoomDeltaY, value: 3)
    event.setDoubleValueField(Field.sourceProcessAlias, value: Double(mach_absolute_time()))
    event.setDoubleValueField(Field.positionX, value: 0.1)
    if phase == Phase.ended {
      event.setDoubleValueField(Field.velocityX, value: goToHigherIndex ? -9999 : 9999)
    }
    return augment(event)
  }

  private static func augment(_ event: CGEvent) -> CGEvent? {
    guard let data = CGEventCreateData(kCFAllocatorDefault, event)?.takeRetainedValue() else {
      return nil
    }
    let serialized = data as Data
    let sample = DockSwipeSample(
      phase: event.getIntegerValueField(Field.phase),
      motion: event.getIntegerValueField(Field.motion),
      progress: event.getDoubleValueField(Field.progress),
      positionX: event.getDoubleValueField(Field.positionX),
      positionY: 0,
      velocityX: event.getDoubleValueField(Field.velocityX),
      velocityY: event.getDoubleValueField(Field.velocityY),
      swipeMask: 0,
      timestamp: event.timestamp == 0 ? mach_absolute_time() : event.timestamp
    )
    guard let combined = appendingIOHIDPayload(to: serialized, payload: iohidQueuePayload(sample))
    else {
      return nil
    }
    return CGEventCreateFromData(kCFAllocatorDefault, combined as CFData)?.takeRetainedValue()
  }

  private static func postLegacy(goToHigherIndex: Bool) {
    guard let begin = legacyDock(phase: Phase.began, goToHigherIndex: goToHigherIndex),
      let changed = legacyDock(phase: Phase.changed, goToHigherIndex: goToHigherIndex),
      let end = legacyDock(phase: Phase.ended, goToHigherIndex: goToHigherIndex)
    else {
      return
    }
    let sign: Double = goToHigherIndex ? 1 : -1
    end.setDoubleValueField(Field.velocityX, value: sign * 400)
    end.setDoubleValueField(Field.velocityY, value: 0)
    postPair(begin)
    postPair(changed)
    postPair(end)
  }

  private static func legacyDock(phase: Int64, goToHigherIndex: Bool) -> CGEvent? {
    guard let event = CGEvent(source: nil) else { return nil }
    event.setIntegerValueField(Field.eventType, value: EventType.dockControl)
    event.setIntegerValueField(Field.hidType, value: 23)
    event.setIntegerValueField(Field.phase, value: phase)
    let flags = (goToHigherIndex ? Float.leastNonzeroMagnitude : -Float.leastNonzeroMagnitude)
    event.setIntegerValueField(Field.flagBits, value: Int64(Int32(bitPattern: flags.bitPattern)))
    event.setIntegerValueField(Field.motion, value: 1)
    event.setDoubleValueField(Field.scrollY, value: 0)
    event.setDoubleValueField(Field.zoomDeltaX, value: Double(Float.leastNonzeroMagnitude))
    return event
  }

  private static func postPair(_ dock: CGEvent) {
    guard let companion = CGEvent(source: nil) else { return }
    companion.setIntegerValueField(Field.eventType, value: EventType.gesture)
    dock.post(tap: .cgSessionEventTap)
    companion.post(tap: .cgSessionEventTap)
  }
}
