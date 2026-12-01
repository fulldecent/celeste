import AppKit

/// Opens either one window for the whole arrangement, or one window per display.
final class WindowCoordinator: NSObject, NSWindowDelegate {
  private let preferences: Preferences
  private var panels: [ThumbnailPanel] = []
  private var pictures: [DeskPicture] = []
  private var showingPermission = false
  private var suppressFrameSave = false
  private var userDismissedPermission = false
  private var rebuilding = false
  private var dismissedFrameKeys: Set<String> = []
  private var appliedArrangement: WindowArrangement?
  private var permissionState = PermissionSetupState(
    screenRecordingGranted: false,
    controlGranted: false,
    controlSkipped: false
  )

  var isShowingPermission: Bool { showingPermission }

  var openPanels: [ThumbnailPanel] { panels }

  /// The thumbnail asks for this when a caption edit ends. The first string
  /// is the Space uuid. The second is the typed name, or empty to clear it.
  var onSpaceRename: ((String, String) -> Void)?
  var onAllowScreenRecording: (() -> Void)?
  var onAllowControl: (() -> Void)?
  var onSkipControl: (() -> Void)?
  /// The user closed the last window. The app quits. An internal rebuild
  /// closes panels too, and that close does not call this.
  var onUserClosedWindow: (() -> Void)?
  private var didRequestQuit = false

  init(preferences: Preferences) {
    self.preferences = preferences
  }

  var excludedWindowIDs: [CGWindowID] {
    panels.compactMap { panel in
      panel.windowNumber > 0 ? CGWindowID(panel.windowNumber) : nil
    }
  }

  func show(pictures: [DeskPicture]) {
    self.pictures = pictures
    showingPermission = false
    if panels.contains(where: { $0.wantsFullScreen || $0.styleMask.contains(.fullScreen) }) {
      apply(pictures, arrangement: preferences.arrangement)
      return
    }
    let arrangement = preferences.arrangement
    if appliedArrangement != arrangement {
      dismissedFrameKeys.removeAll()
      appliedArrangement = arrangement
    }
    if arrangement == .unified, dismissedFrameKeys.contains(Self.unifiedKey) {
      return
    }
    if panelStructureMatches(pictures, arrangement: arrangement) {
      apply(pictures, arrangement: arrangement)
    } else {
      rebuild(pictures, arrangement: arrangement, permission: false)
    }
    applyChrome()
  }

  /// The minute timer uses this. Closing the welcome window quits, so a
  /// refresh in the moment before quit must not open it again.
  func showPermissionIfNeeded(_ state: PermissionSetupState) {
    guard !userDismissedPermission else { return }
    showPermissionSetup(state)
  }

  func showPermissionSetup(_ state: PermissionSetupState) {
    userDismissedPermission = false
    showingPermission = true
    permissionState = state
    if panels.count != 1 || panels.first?.frameKey != Self.permissionKey {
      rebuild([], arrangement: .unified, permission: true)
    }
    guard let panel = panels.first else { return }
    let alreadyVisible = panel.isVisible
    panel.title = "Celeste"
    bindPermissionActions(panel)
    panel.thumbnailView.permissionSetup = state
    applyChrome()
    if !alreadyVisible {
      panel.orderFrontRegardless()
    }
  }

  func setOpacity(_ value: Double) {
    for panel in panels {
      panel.alphaValue = value
    }
  }

  func setFloatOnTop(_ enabled: Bool) {
    for panel in panels {
      // Full screen, and the moment before the mask includes `.fullScreen`,
      // has to stay at the normal level. A later photograph must not lift
      // that panel back to floating.
      if panel.wantsFullScreen
        || panel.styleMask.contains(.fullScreen)
        || panel.collectionBehavior.contains(.fullScreenPrimary)
      {
        panel.level = .normal
        continue
      }
      panel.level = enabled ? .floating : .normal
    }
  }

  func reopen() {
    dismissedFrameKeys.removeAll()
    if panels.isEmpty {
      if showingPermission {
        showPermissionSetup(permissionState)
      } else {
        show(pictures: pictures)
      }
      return
    }
    for panel in panels {
      panel.orderFrontRegardless()
    }
  }

  func windowDidMove(_ notification: Notification) {
    saveFrame(of: notification.object as? ThumbnailPanel)
  }

  func windowDidEndLiveResize(_ notification: Notification) {
    saveFrame(of: notification.object as? ThumbnailPanel)
  }

  func windowWillEnterFullScreen(_ notification: Notification) {
    suppressFrameSave = true
    (notification.object as? NSWindow)?.level = .normal
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    (notification.object as? ThumbnailPanel)?.restoreFloatingChrome()
    suppressFrameSave = false
    applyChrome()
  }

  func windowDidFailToEnterFullScreen(_ window: NSWindow) {
    (window as? ThumbnailPanel)?.restoreFloatingChrome()
    suppressFrameSave = false
    applyChrome()
  }

  func windowWillClose(_ notification: Notification) {
    guard let panel = notification.object as? ThumbnailPanel else { return }
    let userClose = !rebuilding
    if panel.frameKey == Self.permissionKey {
      userDismissedPermission = true
    } else if userClose {
      dismissedFrameKeys.insert(panel.frameKey)
    }
    panels.removeAll { $0 === panel }
    // One window per screen can close a single display and leave the others.
    // The last close quits. A rebuild closes every panel and must not quit.
    guard userClose, panels.isEmpty, !didRequestQuit else { return }
    didRequestQuit = true
    onUserClosedWindow?()
  }

  private static let permissionKey = "permission"

  private func panelStructureMatches(_ pictures: [DeskPicture], arrangement: WindowArrangement)
    -> Bool
  {
    guard !showingPermission, !panels.isEmpty else { return false }
    switch arrangement {
    case .unified:
      return panels.count == 1 && panels[0].frameKey == Self.unifiedKey
    case .perScreen:
      let displays = displayUUIDs(in: pictures).filter { !dismissedFrameKeys.contains($0) }
      return Set(panels.map(\.frameKey)) == Set(displays) && panels.count == displays.count
    }
  }

  private func apply(_ pictures: [DeskPicture], arrangement: WindowArrangement) {
    switch arrangement {
    case .unified:
      guard let panel = panels.first else { return }
      configure(
        panel,
        pictures: pictures,
        title: "Celeste",
        includesDisplayName: displayUUIDs(in: pictures).count > 1
      )
    case .perScreen:
      for panel in panels {
        let group = pictures.filter { $0.displayUUID == panel.frameKey }
        guard let first = group.first else { continue }
        configure(
          panel,
          pictures: group,
          title: first.name,
          includesDisplayName: false
        )
      }
    }
  }

  private func rebuild(_ pictures: [DeskPicture], arrangement: WindowArrangement, permission: Bool)
  {
    didRequestQuit = false
    let existing = panels
    rebuilding = true
    for panel in existing {
      panel.delegate = nil
      panel.orderOut(nil)
      panel.close()
    }
    rebuilding = false
    panels = []

    if permission {
      let screen = NSScreen.screens.first ?? NSScreen.main
      let panel = makePanel(
        pictures: [],
        title: "Celeste",
        frameKey: Self.permissionKey,
        ratio: 16.0 / 9.0,
        includesDisplayName: false,
        screen: screen,
        preferredWidth: 720,
        rememberFrame: false
      )
      bindPermissionActions(panel)
      panel.thumbnailView.permissionSetup = permissionState
      panels = [panel]
      return
    }

    switch arrangement {
    case .unified:
      let screen = NSScreen.screens.first
      panels = [
        makePanel(
          pictures: pictures,
          title: "Celeste",
          frameKey: Self.unifiedKey,
          ratio: contentRatio(for: pictures),
          includesDisplayName: displayUUIDs(in: pictures).count > 1,
          screen: screen,
          preferredWidth: 420,
          rememberFrame: true
        )
      ]
    case .perScreen:
      panels = displayUUIDs(in: pictures).filter { !dismissedFrameKeys.contains($0) }.map { uuid in
        let group = pictures.filter { $0.displayUUID == uuid }
        return makePanel(
          pictures: group,
          title: group.first?.name ?? "Celeste",
          frameKey: uuid,
          ratio: contentRatio(for: group),
          includesDisplayName: false,
          screen: SpaceMonitor.screen(forDisplayUUID: uuid),
          preferredWidth: 300,
          rememberFrame: true
        )
      }
    }
    for panel in panels {
      panel.orderFrontRegardless()
    }
  }

  private func makePanel(
    pictures: [DeskPicture],
    title: String,
    frameKey: String,
    ratio: CGFloat,
    includesDisplayName: Bool,
    screen: NSScreen?,
    preferredWidth: CGFloat,
    rememberFrame: Bool
  ) -> ThumbnailPanel {
    let visible =
      screen?.visibleFrame ?? NSScreen.main?.visibleFrame
      ?? NSRect(x: 0, y: 0, width: 800, height: 600)
    let content = initialContentSize(ratio: ratio, fitting: visible, preferredWidth: preferredWidth)
    let panel = ThumbnailPanel(
      contentRect: NSRect(origin: .zero, size: content),
      title: title,
      frameKey: frameKey
    )
    panel.delegate = self
    if frameKey == Self.permissionKey {
      panel.contentMinSize = NSSize(
        width: min(PermissionWindowMetrics.minimumContentWidth, max(180, visible.width * 0.9)),
        height: min(PermissionWindowMetrics.minimumContentHeight, max(100, visible.height * 0.8))
      )
    }
    configure(panel, pictures: pictures, title: title, includesDisplayName: includesDisplayName)
    if rememberFrame, let saved = preferences.frame(for: frameKey), frameIsMostlyOnAScreen(saved) {
      panel.setFrame(saved, display: false)
    } else {
      let size = panel.frame.size
      panel.setFrameOrigin(
        NSPoint(
          x: visible.maxX - size.width - 16,
          y: visible.minY + 16
        ))
    }
    return panel
  }

  private func configure(
    _ panel: ThumbnailPanel,
    pictures: [DeskPicture],
    title: String,
    includesDisplayName: Bool
  ) {
    panel.title = title
    panel.thumbnailView.permissionSetup = nil
    panel.thumbnailView.onSpaceNameCommit = onSpaceRename
    bindPermissionActions(panel)
    panel.thumbnailView.includesDisplayName = includesDisplayName
    panel.thumbnailView.pictures = pictures
  }

  func applyLabelStyle() {
    let pointSize = preferences.labelSize.pointSize
    let fill = preferences.backgroundColor
    for panel in panels {
      panel.thumbnailView.labelPointSize = pointSize
      // The welcome cards use the light appearance and dark label text.
      // The thumbnail background must not paint that window, or a black
      // field hides the words.
      let field = panel.frameKey == Self.permissionKey ? NSColor.white : fill
      panel.thumbnailView.backgroundFill = field
      panel.backgroundColor = field
    }
  }

  private func applyChrome() {
    setOpacity(preferences.opacity)
    setFloatOnTop(preferences.floatOnTop)
    applyLabelStyle()
  }

  private func bindPermissionActions(_ panel: ThumbnailPanel) {
    panel.thumbnailView.onAllowScreenRecording = onAllowScreenRecording
    panel.thumbnailView.onAllowControl = onAllowControl
    panel.thumbnailView.onSkipControl = onSkipControl
  }

  private func saveFrame(of panel: ThumbnailPanel?) {
    guard let panel, panel.frameKey != Self.permissionKey else { return }
    guard !suppressFrameSave, !panel.styleMask.contains(.fullScreen) else { return }
    preferences.setFrame(panel.frame, for: panel.frameKey)
  }

  /// The Window menu acts on the panel under the pointer, or the frontmost one.
  func panelToFillDisplay() -> ThumbnailPanel? {
    if let key = NSApp.keyWindow as? ThumbnailPanel, panels.contains(where: { $0 === key }) {
      return key
    }
    let mouse = NSEvent.mouseLocation
    if let hit = panels.first(where: { $0.isVisible && $0.frame.contains(mouse) }) {
      return hit
    }
    return panels.first(where: \.isVisible) ?? panels.first
  }

  private static let unifiedKey = "unified"

  private func displayUUIDs(in pictures: [DeskPicture]) -> [String] {
    var seen: [String] = []
    for picture in pictures where !seen.contains(picture.displayUUID) {
      seen.append(picture.displayUUID)
    }
    return seen
  }

  private func contentRatio(for pictures: [DeskPicture]) -> CGFloat {
    let union = unionFrame(pictures.map(\.frame))
    guard union.width > 1, union.height > 1 else { return 16.0 / 10.0 }
    return union.width / union.height
  }

  private func initialContentSize(ratio: CGFloat, fitting visible: CGRect, preferredWidth: CGFloat)
    -> NSSize
  {
    let safeRatio = ratio > 0 ? ratio : 16.0 / 10.0
    var width = min(preferredWidth, visible.width * 0.9)
    var height = width / safeRatio
    let maxHeight = visible.height * 0.8
    if height > maxHeight {
      height = maxHeight
      width = height * safeRatio
    }
    width = max(width, 180)
    return NSSize(width: width, height: width / safeRatio)
  }

  private func frameIsMostlyOnAScreen(_ frame: NSRect) -> Bool {
    let area = frame.width * frame.height
    guard area > 1 else { return false }
    let visibleArea = NSScreen.screens.reduce(CGFloat(0)) { sum, screen in
      let intersection = frame.intersection(screen.frame)
      guard !intersection.isNull else { return sum }
      return sum + intersection.width * intersection.height
    }
    return visibleArea / area > 0.4
  }
}
