import AppKit

extension Notification.Name {
  static let celestialScreenRecordingGranted = Notification.Name("celestial.screenRecordingGranted")
}

/// The floating window joins every Space, including another app's full-screen Space.
/// A utility window cannot also be `fullScreenPrimary`, so this set leaves the green button as Zoom.
let floatingPanelBehavior: NSWindow.CollectionBehavior = [
  .canJoinAllSpaces, .stationary, .fullScreenAuxiliary,
]

/// Used only after the utility title bar is removed. That bar is what blocks a full-screen Space.
/// `.managed` is required with `.fullScreenPrimary`. Without it the transition starts and then fails.
let fullScreenPanelBehavior: NSWindow.CollectionBehavior = [.managed, .fullScreenPrimary]

/// Utility panel. `NSWindow.StyleMask.utilityWindow` is the system chrome with
/// the smaller title bar.
final class ThumbnailPanel: NSPanel {
  let frameKey: String
  let thumbnailView = ThumbnailView()

  init(contentRect: NSRect, title: String, frameKey: String) {
    self.frameKey = frameKey
    super.init(
      contentRect: contentRect,
      styleMask: [
        .titled, .closable, .miniaturizable, .resizable, .utilityWindow, .nonactivatingPanel,
      ],
      backing: .buffered,
      defer: false
    )
    self.title = title
    // NSPanel releases itself on close. Under ARC that is an extra release.
    isReleasedWhenClosed = false
    // NSPanel hides when the app resigns active. The thumbnail has to stay up.
    hidesOnDeactivate = false
    becomesKeyOnlyIfNeeded = true
    isMovableByWindowBackground = true
    isFloatingPanel = false
    // The window has to be on the display at the moment the Space changes,
    // because that is when the new photograph is taken.
    collectionBehavior = floatingPanelBehavior
    isRestorable = false
    animationBehavior = .none
    backgroundColor = .white
    // A floor on both sides, not a ratio. The cells keep their own aspect
    // ratio inside whatever frame the user drags out.
    contentMinSize = NSSize(width: 180, height: 100)
    contentView = thumbnailView
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  var chromeHeight: CGFloat {
    frame.height - contentLayoutRect.height
  }

  /// The panel stays out of the way until a caption is being typed. A
  /// nonactivating panel can take the keyboard without taking the menu bar.
  /// A full-screen Space cannot. The other display keeps the keyboard until
  /// this app is the active one, so the edit activates Celeste and then
  /// claims the field again on the next turn, after activation settles.
  func focusForNameEdit(field: NSTextField?) {
    acceptsKeyForNameEdit = true
    becomesKeyOnlyIfNeeded = false
    let fullscreen = styleMask.contains(.fullScreen)
    if fullscreen {
      // Called from the double-click, which is the user gesture that lets
      // this full-screen display take the keyboard from the other screen.
      NSApp.activate()
    }
    claimNameEditField(field)
    guard fullscreen, let field else { return }
    DispatchQueue.main.async { [weak self, weak field] in
      guard let self, let field, self.acceptsKeyForNameEdit else { return }
      NSApp.activate()
      self.claimNameEditField(field)
    }
  }

  private func claimNameEditField(_ field: NSTextField?) {
    makeKey()
    if canBecomeMain {
      makeMain()
    }
    guard let field else { return }
    makeFirstResponder(field)
    field.selectText(nil)
  }

  func releaseNameEditFocus() {
    acceptsKeyForNameEdit = false
    makeFirstResponder(nil)
    if isKeyWindow {
      resignKey()
    }
    becomesKeyOnlyIfNeeded = true
  }

  private var acceptsKeyForNameEdit = false

  override var canBecomeKey: Bool {
    if acceptsKeyForNameEdit || !styleMask.contains(.utilityWindow) { return true }
    return super.canBecomeKey
  }

  /// A panel that cannot become main is refused by `toggleFullScreen`. The
  /// utility title bar is the resting state, and that state stays out of the
  /// menu bar. Full screen removes the bar first, and only then is main allowed.
  override var canBecomeMain: Bool {
    !styleMask.contains(.utilityWindow)
  }

  /// True from the moment a full-screen Space is requested until it is left.
  /// A Space notification arrives in that gap, before the style mask includes
  /// `.fullScreen`, and must not put the floating window back.
  private(set) var wantsFullScreen = false
  private var fullScreenEntryQueued = false

  /// The utility title bar cannot enter a full-screen Space. It comes back
  /// when the Space is left. `canJoinAllSpaces` and `stationary` also have to
  /// be off, or the window never moves into the new Space. A floating level
  /// is refused the same way, so the level drops before the transition starts.
  func beginFullScreenTransition() {
    wantsFullScreen = true
    styleMask.remove(.utilityWindow)
    styleMask.remove(.nonactivatingPanel)
    styleMask.insert(.titled)
    styleMask.insert(.resizable)
    level = .normal
    isFloatingPanel = false
    hidesOnDeactivate = false
    animationBehavior = .default
    collectionBehavior = fullScreenPanelBehavior
  }

  /// The small window gets its thin title bar back and joins every Space again.
  func restoreFloatingChrome() {
    wantsFullScreen = false
    fullScreenEntryQueued = false
    styleMask.insert(.utilityWindow)
    styleMask.insert(.nonactivatingPanel)
    level = .normal
    animationBehavior = .none
    collectionBehavior = floatingPanelBehavior
  }

  /// The green button on the mini window. Click enters full screen. Option-click
  /// still zooms, which is the button's old behavior.
  override func zoom(_ sender: Any?) {
    if NSEvent.modifierFlags.contains(.option) {
      super.zoom(sender)
      return
    }
    toggleFullScreen(nil)
  }

  override func toggleFullScreen(_ sender: Any?) {
    if styleMask.contains(.fullScreen) {
      super.toggleFullScreen(nil)
      return
    }
    beginFullScreenTransition()
    NSApp.activate()
    makeKeyAndOrderFront(nil)
    // The menu that sent this action is still tracking. Asking for the Space
    // on the next turn is what lets a click on the mini window succeed.
    guard !fullScreenEntryQueued else { return }
    fullScreenEntryQueued = true
    DispatchQueue.main.async { [weak self] in
      self?.enterFullScreenNow()
    }
  }

  private func enterFullScreenNow() {
    fullScreenEntryQueued = false
    guard wantsFullScreen, !styleMask.contains(.fullScreen) else { return }
    beginFullScreenTransition()
    super.toggleFullScreen(nil)
  }

  /// The transition can fail after the blocking behaviors are already gone.
  @objc func _didFailToEnterFullScreen() {
    restoreFloatingChrome()
    guard let superclass = class_getSuperclass(ThumbnailPanel.self),
      let method = class_getInstanceMethod(superclass, #selector(_didFailToEnterFullScreen))
    else { return }
    typealias Imp = @convention(c) (AnyObject, Selector) -> Void
    let imp = unsafeBitCast(method_getImplementation(method), to: Imp.self)
    imp(self, #selector(_didFailToEnterFullScreen))
  }
}

/// Drawn in a cell that has never been photographed.
let emptySpaceMark = "?"

/// Hover text for a cell that has never been photographed.
func emptySpaceTooltip(hasImage: Bool) -> String? {
  guard !hasImage else { return nil }
  return "Switch to this Space to get the first screenshot"
}

/// The Space whose caption a double-click can edit. The Space does not have
/// to be the current one. A single click is the switch, and it waits so this
/// gesture can cancel it.
func editableSpaceUUID(clickCount: Int, picture: DeskPicture) -> String? {
  guard clickCount >= 2, let uuid = picture.spaceUUID, !uuid.isEmpty else {
    return nil
  }
  return uuid
}

private final class SpaceCellAccessibilityElement: NSAccessibilityElement {
  var onPress: (() -> Void)?

  override func accessibilityPerformPress() -> Bool {
    guard let onPress else { return false }
    onPress()
    return true
  }
}

final class ThumbnailView: NSView, NSTextFieldDelegate {
  var pictures: [DeskPicture] = [] {
    didSet { picturesDidChange() }
  }
  var includesDisplayName = true
  /// Called with the Space uuid and the typed name. An empty name clears it.
  var onSpaceNameCommit: ((String, String) -> Void)?
  var onAllowScreenRecording: (() -> Void)?
  var onAllowControl: (() -> Void)?
  var onSkipControl: (() -> Void)?
  /// Set by tests. The running app switches Spaces directly.
  var onSwitchSpace: ((_ displayUUID: String, _ spaceUUID: String) -> Void)?
  var labelPointSize: CGFloat = LabelSize.small.pointSize {
    didSet { needsDisplay = true }
  }
  var labelColor: NSColor = .white {
    didSet { needsDisplay = true }
  }
  /// The field around the photographs. White is the color it starts on.
  var backgroundFill: NSColor = .white {
    didSet { needsDisplay = true }
  }
  var permissionSetup: PermissionSetupState? {
    didSet { updatePermissionVisibility() }
  }

  private let permissionView = PermissionSetupView()
  private var nameEditor: CaptionEditor?
  private var editingUUID: String?
  private var editingOriginal = ""
  private var pendingEditUUID: String?
  private var pendingSwitch: DispatchWorkItem?
  private var endingNameEdit = false
  private var discardNameEdit = false
  private var acceptNameEditEnd = false
  private var nameEditGeneration = 0

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    permissionView.isHidden = true
    permissionView.onAllowRead = { [weak self] in self?.onAllowScreenRecording?() }
    permissionView.onAllowControl = { [weak self] in self?.onAllowControl?() }
    permissionView.onSkipControl = { [weak self] in self?.onSkipControl?() }
    addSubview(permissionView)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  override var isOpaque: Bool { true }

  override func isAccessibilityElement() -> Bool { false }

  override func accessibilityRole() -> NSAccessibility.Role? { .group }

  override func accessibilityChildren() -> [Any]? {
    // Setup cards and the caption editor are real subviews. Replacing
    // their accessibility children hides those buttons and the text field.
    if permissionSetup != nil || nameEditor != nil {
      return super.accessibilityChildren()
    }
    return displaySlots().map { picture, drawn in
      let element = SpaceCellAccessibilityElement()
      element.setAccessibilityParent(self)
      element.setAccessibilityRole(.button)
      let caption = picture.caption(includingName: includesDisplayName)
      let label = picture.isCurrent ? "\(caption), current Space" : caption
      element.setAccessibilityLabel(label)
      element.setAccessibilityFrameInParentSpace(drawn)
      element.onPress = {
        guard let spaceUUID = picture.spaceUUID, !picture.isCurrent else { return }
        SpaceSwitch.activate(displayUUID: picture.displayUUID, spaceUUID: spaceUUID)
      }
      return element
    }
  }

  /// The first click has to reach this view while another app is active.
  /// The panel does not activate, so the menu bar stays where it was.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    true
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: permissionSetup == nil ? .pointingHand : .arrow)
    if let nameEditor {
      addCursorRect(nameEditor.frame, cursor: .iBeam)
    }
  }

  /// A short press switches to the Space under the pointer, after a wait that
  /// tells a double-click apart from a single click. A drag still moves the
  /// window. A double-click renames that Space and does not switch to it.
  override func mouseDown(with event: NSEvent) {
    if nameEditor != nil {
      finishNameEdit(commit: true)
    }
    guard let window else { return }
    let startInWindow = event.locationInWindow
    let start = convert(startInWindow, from: nil)
    if event.clickCount >= 2 {
      cancelPendingSwitch()
      pendingEditUUID = nil
      if permissionSetup == nil,
        let index = pictureIndex(at: start, pictures: pictures, viewSize: bounds.size)
      {
        let picture = pictures[index]
        pendingEditUUID = editableSpaceUUID(clickCount: event.clickCount, picture: picture)
        if pendingEditUUID != nil, window.styleMask.contains(.fullScreen) {
          NSApp.activate()
        }
      }
      return
    }
    pendingEditUUID = nil
    var released = false
    while true {
      guard
        let next = window.nextEvent(
          matching: [.leftMouseDragged, .leftMouseUp],
          until: .distantFuture,
          inMode: .eventTracking,
          dequeue: true
        )
      else { return }
      if next.type == .leftMouseUp {
        released = true
        break
      }
      let moved = hypot(
        next.locationInWindow.x - startInWindow.x,
        next.locationInWindow.y - startInWindow.y
      )
      if moved > 4 {
        window.performDrag(with: event)
        return
      }
    }
    guard released, permissionSetup == nil else { return }
    guard let index = pictureIndex(at: start, pictures: pictures, viewSize: bounds.size) else {
      return
    }
    let picture = pictures[index]
    guard let spaceUUID = picture.spaceUUID, !spaceUUID.isEmpty, !picture.isCurrent else {
      return
    }
    queueSpaceSwitch(displayUUID: picture.displayUUID, spaceUUID: spaceUUID)
  }

  /// Waits out the system's double-click interval. A second click cancels this.
  func queueSpaceSwitch(displayUUID: String, spaceUUID: String) {
    cancelPendingSwitch()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.pendingSwitch = nil
      if let onSwitchSpace = self.onSwitchSpace {
        onSwitchSpace(displayUUID, spaceUUID)
      } else {
        SpaceSwitch.activate(displayUUID: displayUUID, spaceUUID: spaceUUID)
      }
    }
    pendingSwitch = work
    DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
  }

  private func cancelPendingSwitch() {
    pendingSwitch?.cancel()
    pendingSwitch = nil
  }

  override func mouseUp(with event: NSEvent) {
    guard let uuid = pendingEditUUID else { return }
    pendingEditUUID = nil
    guard permissionSetup == nil,
      let picture = pictures.first(where: { sameSpaceUUID($0.spaceUUID, uuid) })
    else { return }
    beginNameEdit(picture)
  }

  override func draw(_ dirtyRect: NSRect) {
    backgroundFill.setFill()
    dirtyRect.fill()
    guard permissionSetup == nil else { return }
    drawDisplaySeparators()

    for (picture, drawn) in displaySlots() {
      let imageRect = drawPicture(picture, in: drawn)
      if !picture.isCurrent {
        drawUnselectedShade(in: drawn)
      }
      if !sameSpaceUUID(picture.spaceUUID, editingUUID) {
        drawCaption(picture.caption(includingName: includesDisplayName), in: imageRect)
      }
      if picture.isCurrent {
        drawCurrentBorder(around: drawn)
      }
    }
  }

  func beginRename(spaceUUID: String) -> Bool {
    cancelPendingSwitch()
    guard let picture = pictures.first(where: { sameSpaceUUID($0.spaceUUID, spaceUUID) }) else {
      return false
    }
    beginNameEdit(picture)
    return true
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let delegate = NSApp.delegate as? AppDelegate
    guard permissionSetup == nil else {
      return delegate?.settingsMenu(includingQuit: true)
    }
    let point = convert(event.locationInWindow, from: nil)
    if let index = pictureIndex(at: point, pictures: pictures, viewSize: bounds.size) {
      return delegate?.spaceMenu(for: pictures[index])
    }
    return delegate?.settingsMenu(
      includingQuit: true,
      newSpaceDisplayUUID: displayUUID(at: point, pictures: pictures, viewSize: bounds.size)
    )
  }

  override func rightMouseDown(with event: NSEvent) {
    cancelPendingSwitch()
    guard let menu = menu(for: event) else {
      super.rightMouseDown(with: event)
      return
    }
    // popUpContextMenu tracks this click in place. Activating the app
    // would swap the menu bar, which this panel is built not to do.
    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    positionNameField()
    if nameEditor != nil {
      window?.invalidateCursorRects(for: self)
    }
  }

  override func layout() {
    super.layout()
    positionNameField()
    permissionView.frame = bounds
    installEmptySpaceTooltips()
  }

  func view(
    _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
    userData data: UnsafeMutableRawPointer?
  ) -> String {
    emptySpaceTooltip(hasImage: false) ?? ""
  }

  private func installEmptySpaceTooltips() {
    removeAllToolTips()
    guard permissionSetup == nil else { return }
    for (picture, slot) in displaySlots()
    where emptySpaceTooltip(hasImage: picture.image != nil) != nil {
      addToolTip(slot, owner: self, userData: nil)
    }
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
    -> Bool
  {
    if commandSelector == #selector(NSResponder.insertNewline(_:)) {
      scheduleNameEditEnd(commit: true)
      return true
    }
    if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
      discardNameEdit = true
      scheduleNameEditEnd(commit: false)
      return true
    }
    return false
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    guard acceptNameEditEnd else { return }
    guard let field = notification.object as? NSTextField, field === nameEditor?.field else {
      return
    }
    let commit = !discardNameEdit
    discardNameEdit = false
    finishNameEdit(commit: commit)
  }

  private func picturesDidChange() {
    needsDisplay = true
    installEmptySpaceTooltips()
    NSAccessibility.post(element: self, notification: .layoutChanged)
    guard let editingUUID else { return }
    if pictures.contains(where: { sameSpaceUUID($0.spaceUUID, editingUUID) }) {
      needsLayout = true
      return
    }
    finishNameEdit(commit: true)
  }

  private func updatePermissionVisibility() {
    if permissionSetup != nil {
      pendingEditUUID = nil
      finishNameEdit(commit: true)
    }
    let showing = permissionSetup != nil
    if let permissionSetup {
      permissionView.apply(permissionSetup)
    }
    permissionView.isHidden = !showing
    needsLayout = true
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
  }

  private func beginNameEdit(_ picture: DeskPicture) {
    guard permissionSetup == nil, let uuid = picture.spaceUUID else { return }
    finishNameEdit(commit: true)
    let caption = picture.caption(includingName: includesDisplayName)
    let ink = captionInk(for: labelColor)
    let editor = CaptionEditor(text: caption, font: labelFont, textColor: ink.text, pill: ink.pill)
    editor.field.delegate = self
    nameEditor = editor
    editingUUID = uuid
    editingOriginal = caption
    addSubview(editor)
    positionNameField()
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
    acceptNameEditEnd = false
    // A hidden window cannot become key. Taking focus then ends editing
    // at once, which would remove the field before a key arrives.
    if let panel = window as? ThumbnailPanel, panel.isVisible {
      panel.focusForNameEdit(field: editor.field)
    }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.nameEditor != nil else { return }
      self.acceptNameEditEnd = true
    }
  }

  /// Keyboard commands end editing after the field editor returns, so the
  /// editor is not removed from inside its own key handler.
  private func scheduleNameEditEnd(commit: Bool) {
    let generation = nameEditGeneration
    DispatchQueue.main.async { [weak self] in
      guard let self, self.nameEditGeneration == generation else { return }
      self.finishNameEdit(commit: commit)
    }
  }

  private func finishNameEdit(commit: Bool) {
    guard !endingNameEdit, nameEditor != nil || editingUUID != nil else { return }
    endingNameEdit = true
    nameEditGeneration += 1
    discardNameEdit = false
    acceptNameEditEnd = false
    defer { endingNameEdit = false }
    let uuid = editingUUID
    let text = nameEditor?.field.stringValue ?? ""
    let original = editingOriginal
    editingUUID = nil
    editingOriginal = ""
    let editor = nameEditor
    nameEditor = nil
    editor?.field.delegate = nil
    (window as? ThumbnailPanel)?.releaseNameEditFocus()
    editor?.removeFromSuperview()
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
    guard commit, let uuid else { return }
    switch spaceNameCommit(edited: text, original: original) {
    case .unchanged:
      break
    case .clear:
      onSpaceNameCommit?(uuid, "")
    case .set(let name):
      onSpaceNameCommit?(uuid, name)
    }
  }

  private func positionNameField() {
    guard let editor = nameEditor, let editingUUID else { return }
    guard
      let match = displaySlots().first(where: { sameSpaceUUID($0.picture.spaceUUID, editingUUID) })
    else {
      return
    }
    let imageRect = imageRect(for: match.picture, in: match.drawn)
    editor.frame = captionEditorRect(in: imageRect, font: labelFont)
    editor.isHidden = editor.frame.width < 8 || editor.frame.height < 8
  }

  private func drawDisplaySeparators() {
    let lines = displaySeparators(for: pictures, viewSize: bounds.size)
    guard !lines.isEmpty else { return }
    displaySeparatorColor(on: backgroundFill).setFill()
    for line in lines where line.rect.width > 0 && line.rect.height > 0 {
      NSBezierPath(roundedRect: line.rect, xRadius: 1, yRadius: 1).fill()
    }
  }

  private func displaySlots() -> [(picture: DeskPicture, drawn: CGRect)] {
    zip(pictures, pictureSlots(for: pictures, viewSize: bounds.size)).map { picture, slot in
      (picture, slot)
    }
  }

  private func imageRect(for picture: DeskPicture, in slot: CGRect) -> CGRect {
    guard let image = picture.image, image.width > 0, image.height > 0 else { return slot }
    return aspectFit(CGSize(width: image.width, height: image.height), in: slot)
  }

  private var labelFont: NSFont {
    .systemFont(ofSize: labelPointSize, weight: .medium)
  }

  private func drawPicture(_ picture: DeskPicture, in slot: CGRect) -> CGRect {
    guard let image = picture.image, image.width > 0, image.height > 0 else {
      drawEmptyMark(in: slot)
      return slot
    }
    let fitted = aspectFit(CGSize(width: image.width, height: image.height), in: slot)
    // NSImage draws upright in an NSView. CGContext.draw does not: Core Graphics
    // images are top-down, and the view context is y-up.
    let rendered = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    rendered.draw(
      in: fitted,
      from: .zero,
      operation: .sourceOver,
      fraction: 1,
      respectFlipped: true,
      hints: [.interpolation: NSImageInterpolation.high]
    )
    return fitted
  }

  private func drawEmptyMark(in slot: CGRect) {
    let size = min(72, max(17, slot.height * 0.42))
    let font = NSFont.systemFont(ofSize: size, weight: .medium)
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor.secondaryLabelColor,
      .paragraphStyle: paragraph,
    ]
    let text = emptySpaceMark as NSString
    let measured = text.size(withAttributes: attributes)
    guard measured.width <= slot.width - 4, measured.height <= slot.height - 4 else { return }
    let rect = NSRect(
      x: slot.minX,
      y: slot.midY - measured.height / 2,
      width: slot.width,
      height: measured.height
    )
    text.draw(in: rect, withAttributes: attributes)
  }

  private func drawCaption(_ text: String, in imageRect: CGRect) {
    let font = labelFont
    guard imageRect.height > font.pointSize + 18, imageRect.width > font.pointSize * 4 else {
      return
    }
    let ink = captionInk(for: labelColor)
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: ink.text,
      .paragraphStyle: paragraph,
    ]
    let padding = NSSize(width: 8, height: 3)
    let measured = (text as NSString).size(withAttributes: attributes)
    let pillWidth = min(measured.width + padding.width * 2, imageRect.width - 16)
    let pill = NSRect(
      x: imageRect.minX + 8,
      y: imageRect.minY + 8,
      width: max(0, pillWidth),
      height: measured.height + padding.height * 2
    )
    ink.pill.setFill()
    NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
    let textRect = pill.insetBy(dx: padding.width, dy: padding.height)
    (text as NSString).draw(in: textRect, withAttributes: attributes)
  }

  private func drawUnselectedShade(in slot: CGRect) {
    guard slot.width > 2, slot.height > 2 else { return }
    NSColor.black.withAlphaComponent(0.42).setFill()
    NSBezierPath(rect: slot).fill()
  }

  private func drawCurrentBorder(around slot: CGRect) {
    let outer = slot.insetBy(dx: 3, dy: 3)
    guard outer.width > 8, outer.height > 8 else { return }
    let accent = NSBezierPath(roundedRect: outer, xRadius: 6, yRadius: 6)
    accent.lineWidth = 6
    NSColor.controlAccentColor.setStroke()
    accent.stroke()
    let inner = outer.insetBy(dx: 4, dy: 4)
    guard inner.width > 4, inner.height > 4 else { return }
    let hairline = NSBezierPath(roundedRect: inner, xRadius: 3, yRadius: 3)
    hairline.lineWidth = 2
    NSColor.white.setStroke()
    hairline.stroke()
  }
}

func unionFrame(_ frames: [CGRect]) -> CGRect {
  guard var union = frames.first else { return .zero }
  for frame in frames.dropFirst() {
    union = union.union(frame)
  }
  return union
}

private func sameSpaceUUID(_ lhs: String?, _ rhs: String?) -> Bool {
  guard let lhs, let rhs else { return false }
  return lhs.caseInsensitiveCompare(rhs) == .orderedSame
}

private func captionEditorRect(in imageRect: CGRect, font: NSFont) -> CGRect {
  let lineHeight = ceil(("Ag" as NSString).size(withAttributes: [.font: font]).height)
  let height = min(lineHeight + 6, max(16, imageRect.height - 16))
  return NSRect(
    x: imageRect.minX + 8,
    y: imageRect.minY + 8,
    width: max(48, imageRect.width - 16),
    height: height
  )
}

private final class CaptionEditor: NSView {
  let field: NSTextField

  init(text: String, font: NSFont, textColor: NSColor, pill: NSColor) {
    let cell = CaptionFieldCell(textCell: text)
    cell.isEditable = true
    cell.isSelectable = true
    cell.isBordered = false
    cell.isBezeled = false
    cell.drawsBackground = false
    cell.font = font
    cell.textColor = textColor
    cell.alignment = .left
    cell.lineBreakMode = .byTruncatingTail
    cell.usesSingleLineMode = true
    cell.isScrollable = true
    cell.wraps = false
    cell.sendsActionOnEndEditing = false
    field = NSTextField(frame: .zero)
    super.init(frame: .zero)
    field.cell = cell
    field.stringValue = text
    field.isEditable = true
    field.isSelectable = true
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = font
    field.textColor = textColor
    wantsLayer = true
    layer?.backgroundColor = pill.cgColor
    layer?.cornerRadius = 5
    layer?.masksToBounds = true
    addSubview(field)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  override func layout() {
    super.layout()
    field.frame = bounds
  }
}

private final class CaptionFieldCell: NSTextFieldCell {
  override func drawingRect(forBounds rect: NSRect) -> NSRect {
    rect.insetBy(dx: 8, dy: 3)
  }

  override func titleRect(forBounds rect: NSRect) -> NSRect {
    drawingRect(forBounds: rect)
  }
}

private func aspectFit(_ imageSize: CGSize, in rect: CGRect) -> CGRect {
  guard imageSize.width > 0, imageSize.height > 0, rect.width > 0, rect.height > 0 else {
    return rect
  }
  let scale = min(rect.width / imageSize.width, rect.height / imageSize.height)
  let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
  return CGRect(
    x: rect.midX - size.width / 2,
    y: rect.midY - size.height / 2,
    width: size.width,
    height: size.height
  )
}
