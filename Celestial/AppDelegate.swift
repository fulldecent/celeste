import AppKit
import ApplicationServices
import Sparkle
import os

@main
enum CelestialMain {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // A regular policy keeps the icon in the Dock. `.accessory` would hide it.
    app.setActivationPolicy(.regular)
    app.run()
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
  let preferences = Preferences()
  private let coordinator: WindowCoordinator
  private let cache = PictureCache()
  private let log = Logger(subsystem: "com.williamentriken.celeste", category: "space")
  private var timer: Timer?
  private var spacePoll: Timer?
  private var switchWork: DispatchWorkItem?
  private var screenWork: DispatchWorkItem?
  private var generation = 0
  private var lastCurrentSignature = ""
  private var lastLayoutSignature = ""
  private var captureInFlight = false
  private var lastCaptureScheduled = Date.distantPast
  private var updaterController: SPUStandardUpdaterController?
  private var unifiedItem: NSMenuItem?
  private var perScreenItem: NSMenuItem?
  private var floatItem: NSMenuItem?
  private var opacityControl: OpacitySliderView?

  /// The public notification fires when the switch starts. A photograph in
  /// that instant records the animation.
  private let spaceSettleDelay: TimeInterval = 0.45
  private let refreshInterval: TimeInterval = 60

  override init() {
    coordinator = WindowCoordinator(preferences: preferences)
    super.init()
    coordinator.onSpaceRename = { [weak self] uuid, name in
      self?.renameSpace(uuid, to: name)
    }
    coordinator.onAllowScreenRecording = { [weak self] in
      self?.allowScreenRecording()
    }
    coordinator.onAllowControl = { [weak self] in
      self?.allowControl()
    }
    coordinator.onSkipControl = { [weak self] in
      self?.skipControl()
    }
    coordinator.onUserClosedWindow = { [weak self] in
      guard let self, !self.runningUnderTests else { return }
      DispatchQueue.main.async {
        NSApp.terminate(nil)
      }
    }
    updaterController = SPUStandardUpdaterController(
      startingUpdater: !runningUnderTests,
      updaterDelegate: nil,
      userDriverDelegate: nil
    )
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    preferences.register()
    installMenus()
    guard !runningUnderTests else { return }
    preferences.expireSpaceNames()

    // Delivered only on the workspace center. NotificationCenter.default stays silent.
    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(spaceDidChange),
      name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(screensDidChange),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(screenRecordingGranted),
      name: .celestialScreenRecordingGranted,
      object: nil
    )

    let snapshot = SpaceMonitor.snapshot()
    remember(snapshot)
    let names = snapshot.screens.map(\.name).joined(separator: ", ")
    log.info(
      "Screens \(snapshot.screens.count) of \(NSScreen.screens.count): \(names, privacy: .public). Spaces \(snapshot.layoutSignature, privacy: .public)"
    )

    let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
      self?.refreshNow()
    }
    timer.tolerance = 6
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer

    // The workspace notification is posted when the animation starts and
    // does not name the Space. Reading the list twice a second is what
    // notices a new Space, and what updates the window when that first
    // read still shows the previous id.
    let poll = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
      self?.noteSpacesChanged()
    }
    poll.tolerance = 0.2
    RunLoop.main.add(poll, forMode: .common)
    spacePoll = poll

    presentCurrentPictures()
    NSApp.activate()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    guard !runningUnderTests, coordinator.isShowingPermission else { return }
    notePermissionChoice()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    // A closed panel stays closed across refreshes. The Dock icon is the
    // explicit reopen, including when another panel is still on screen.
    coordinator.reopen()
    presentCurrentPictures()
    NSApp.activate()
    return true
  }

  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    // The Dock menu does not draw a custom view. An item that exists only to
    // hold the opacity slider shows up there as a disabled row named NSMenuItem.
    settingsMenu(includingQuit: false, showsOpacityControl: false)
  }

  /// Right-click on the area around the Spaces, and the Dock icon, share this menu.
  /// The Dock adds its own Quit, so that copy omits it. A display uuid adds New Space.
  /// The Dock does not pass one.
  func settingsMenu(
    includingQuit: Bool, showsOpacityControl: Bool = true, newSpaceDisplayUUID: String? = nil
  ) -> NSMenu {
    let menu = NSMenu()
    if let newSpaceDisplayUUID {
      let add = menu.addItem(
        withTitle: "New Space", action: #selector(addSpace(_:)), keyEquivalent: "")
      add.target = self
      add.representedObject = newSpaceDisplayUUID
      add.isEnabled = canAddDesktop(
        desktopCount: userDesktopCount(
          on: newSpaceDisplayUUID, snapshot: SpaceMonitor.snapshot()))
      menu.addItem(.separator())
    }
    let unified = menu.addItem(
      withTitle: "Unified Window", action: #selector(chooseUnified(_:)), keyEquivalent: "")
    unified.target = self
    unified.state = preferences.arrangement == .unified ? .on : .off
    let perScreen = menu.addItem(
      withTitle: "One Window per Screen", action: #selector(choosePerScreen(_:)), keyEquivalent: "")
    perScreen.target = self
    perScreen.state = preferences.arrangement == .perScreen ? .on : .off
    menu.addItem(.separator())
    if showsOpacityControl {
      let opacity = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
      opacity.view = OpacitySliderView(
        value: preferences.opacity, target: self, action: #selector(opacityChanged(_:)))
      menu.addItem(opacity)
      menu.addItem(.separator())
    }
    let float = menu.addItem(
      withTitle: "Float on Top", action: #selector(toggleFloat(_:)), keyEquivalent: "")
    float.target = self
    float.state = preferences.floatOnTop ? .on : .off
    menu.addItem(.separator())
    let sizeMenu = NSMenu()
    for size in [LabelSize.small, .medium, .large] {
      let item = sizeMenu.addItem(
        withTitle: size.menuTitle, action: #selector(chooseLabelSize(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = size.rawValue
      item.state = preferences.labelSize == size ? .on : .off
    }
    let sizeItem = NSMenuItem(title: "Label Size", action: nil, keyEquivalent: "")
    sizeItem.submenu = sizeMenu
    menu.addItem(sizeItem)
    let colorMenu = NSMenu()
    for choice in [LabelColorChoice.white, .black, .gray, .custom] {
      let item = colorMenu.addItem(
        withTitle: choice.menuTitle, action: #selector(chooseBackgroundColor(_:)),
        keyEquivalent: "")
      item.target = self
      item.representedObject = choice.rawValue
      item.state = preferences.backgroundColorChoice == choice ? .on : .off
    }
    let colorItem = NSMenuItem(title: "Background Color", action: nil, keyEquivalent: "")
    colorItem.submenu = colorMenu
    menu.addItem(colorItem)
    let screens = SpaceMonitor.attachedScreens().map { ScreenRef(uuid: $0.uuid, name: $0.name) }
    let displays = displayMenuEntries(screens: screens, excluded: preferences.excludedDisplayUUIDs)
    if !displays.isEmpty {
      menu.addItem(.separator())
      let header = menu.addItem(withTitle: "Displays", action: nil, keyEquivalent: "")
      header.isEnabled = false
      for entry in displays {
        let item = menu.addItem(
          withTitle: entry.title, action: #selector(toggleDisplay(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = entry.uuid
        item.state = entry.included ? .on : .off
        item.isEnabled = entry.enabled
      }
    }
    menu.addItem(.separator())
    let updates = menu.addItem(
      withTitle: "Check for Updates…",
      action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
      keyEquivalent: ""
    )
    updates.target = updaterController
    let about = menu.addItem(
      withTitle: "About Celeste", action: #selector(showAbout(_:)), keyEquivalent: "")
    about.target = self
    if includingQuit {
      let quit = menu.addItem(
        withTitle: "Quit Celeste", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""
      )
      quit.target = NSApp
    }
    return menu
  }

  /// Right-click on a Space. Rename edits the caption. Close removes that desktop.
  func spaceMenu(for picture: DeskPicture) -> NSMenu {
    let menu = NSMenu()
    let rename = menu.addItem(
      withTitle: "Rename", action: #selector(renameSpaceFromMenu(_:)), keyEquivalent: "")
    rename.target = self
    rename.representedObject = picture.spaceUUID
    rename.isEnabled = picture.spaceUUID?.isEmpty == false
    let close = menu.addItem(
      withTitle: "Close", action: #selector(closeSpaceFromMenu(_:)), keyEquivalent: "")
    close.target = self
    close.representedObject = picture.spaceUUID
    close.isEnabled = canClosePicture(picture)
    return menu
  }

  private func canClosePicture(_ picture: DeskPicture) -> Bool {
    guard let uuid = picture.spaceUUID, !uuid.isEmpty else { return false }
    guard let found = spaceOnDisplay(uuid: uuid, snapshot: SpaceMonitor.snapshot()) else {
      return false
    }
    return canCloseSpace(found.space, on: found.display)
  }

  func applicationWillTerminate(_ notification: Notification) {
    timer?.invalidate()
    spacePoll?.invalidate()
    guard !runningUnderTests else { return }
    preferences.noteSpaceNamesSaved()
  }

  @objc func showAbout(_ sender: Any?) {
    NSApp.activate()
    let bundle = Bundle.main
    let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    NSApp.orderFrontStandardAboutPanel(
      options: aboutPanelOptions(shortVersion: short, bundleVersion: build))
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(addSpace(_:)):
      return spaceMenuActionIsEnabled(
        .newSpace, uuid: menuItem.representedObject as? String, snapshot: SpaceMonitor.snapshot())
    case #selector(renameSpaceFromMenu(_:)):
      return spaceMenuActionIsEnabled(
        .rename, uuid: menuItem.representedObject as? String, snapshot: SpaceMonitor.snapshot())
    case #selector(closeSpaceFromMenu(_:)):
      return spaceMenuActionIsEnabled(
        .close, uuid: menuItem.representedObject as? String, snapshot: SpaceMonitor.snapshot())
    case #selector(toggleDisplay(_:)):
      guard let uuid = menuItem.representedObject as? String else { return false }
      let screens = SpaceMonitor.attachedScreens().map { ScreenRef(uuid: $0.uuid, name: $0.name) }
      return displayMenuEntries(screens: screens, excluded: preferences.excludedDisplayUUIDs)
        .first { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }?.enabled ?? false
    default:
      return true
    }
  }

  @objc func addSpace(_ sender: Any?) {
    guard let uuid = (sender as? NSMenuItem)?.representedObject as? String else { return }
    SpaceActions.addDesktop(onDisplayUUID: uuid)
  }

  @objc func renameSpaceFromMenu(_ sender: Any?) {
    guard let uuid = (sender as? NSMenuItem)?.representedObject as? String else { return }
    DispatchQueue.main.async { [weak self] in
      self?.coordinator.beginRename(spaceUUID: uuid)
    }
  }

  @objc func closeSpaceFromMenu(_ sender: Any?) {
    guard let uuid = (sender as? NSMenuItem)?.representedObject as? String else { return }
    SpaceActions.closeDesktop(uuid: uuid)
  }

  @objc func chooseUnified(_ sender: Any?) {
    preferences.arrangement = .unified
    syncMenuState()
    guard !runningUnderTests else { return }
    presentCurrentPictures()
  }

  @objc func choosePerScreen(_ sender: Any?) {
    preferences.arrangement = .perScreen
    syncMenuState()
    guard !runningUnderTests else { return }
    presentCurrentPictures()
  }

  @objc func toggleFloat(_ sender: Any?) {
    preferences.floatOnTop.toggle()
    coordinator.setFloatOnTop(preferences.floatOnTop)
    syncMenuState()
  }

  @objc func chooseLabelSize(_ sender: Any?) {
    guard let raw = (sender as? NSMenuItem)?.representedObject as? String,
      let size = LabelSize(rawValue: raw)
    else { return }
    preferences.labelSize = size
    coordinator.applyLabelStyle()
  }

  @objc func chooseBackgroundColor(_ sender: Any?) {
    guard let raw = (sender as? NSMenuItem)?.representedObject as? String,
      let choice = LabelColorChoice(rawValue: raw)
    else { return }
    preferences.backgroundColorChoice = choice
    coordinator.applyLabelStyle()
    guard choice == .custom, !runningUnderTests else { return }
    let panel = NSColorPanel.shared
    panel.showsAlpha = false
    panel.isContinuous = true
    panel.color = preferences.customBackgroundColor
    panel.setTarget(self)
    panel.setAction(#selector(customBackgroundColorChanged(_:)))
    NSApp.activate()
    panel.orderFront(nil)
  }

  @objc func customBackgroundColorChanged(_ sender: NSColorPanel) {
    preferences.customBackgroundColor = sender.color
    preferences.backgroundColorChoice = .custom
    coordinator.applyLabelStyle()
  }

  @objc func toggleDisplay(_ sender: Any?) {
    guard let uuid = (sender as? NSMenuItem)?.representedObject as? String else { return }
    let screens = SpaceMonitor.attachedScreens().map(\.uuid)
    preferences.toggleDisplay(uuid, among: screens)
    guard !runningUnderTests else { return }
    guard preferences.permissionSetupComplete else { return }
    coordinator.show(pictures: currentPictures())
    refreshNow()
  }

  func allowScreenRecording() {
    if CGRequestScreenCaptureAccess() {
      NotificationCenter.default.post(name: .celestialScreenRecordingGranted, object: nil)
      return
    }
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    else {
      return
    }
    NSWorkspace.shared.open(url)
  }

  func allowControl() {
    if SpaceSwitch.promptForControl() {
      preferences.controlSkipped = false
    }
    notePermissionChoice()
  }

  func skipControl() {
    preferences.controlSkipped = true
    notePermissionChoice()
  }

  @objc func opacityChanged(_ sender: NSSlider) {
    preferences.opacity = sender.doubleValue
    coordinator.setOpacity(preferences.opacity)
    opacityControl?.setValue(preferences.opacity)
    if let host = sender.superview as? OpacitySliderView {
      host.setValue(preferences.opacity)
    }
  }

  private var runningUnderTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  private func installMenus() {
    let main = NSMenu()

    let appItem = NSMenuItem(title: "Celeste", action: nil, keyEquivalent: "")
    let appMenu = NSMenu(title: "Celeste")
    appMenu.addItem(withTitle: "About Celeste", action: #selector(showAbout(_:)), keyEquivalent: "")
    let updates = appMenu.addItem(
      withTitle: "Check for Updates…",
      action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
      keyEquivalent: ""
    )
    updates.target = updaterController
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Hide Celeste", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = appMenu.addItem(
      withTitle: "Hide Others",
      action: #selector(NSApplication.hideOtherApplications(_:)),
      keyEquivalent: "h"
    )
    hideOthers.keyEquivalentModifierMask = [.option, .command]
    appMenu.addItem(
      withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)),
      keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Quit Celeste", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    appItem.title = "Celeste"
    main.addItem(appItem)

    let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
    let windowMenu = NSMenu(title: "Window")
    unifiedItem = windowMenu.addItem(
      withTitle: "Unified Window", action: #selector(chooseUnified(_:)), keyEquivalent: "1")
    perScreenItem = windowMenu.addItem(
      withTitle: "One Window per Screen",
      action: #selector(choosePerScreen(_:)),
      keyEquivalent: "2"
    )
    windowMenu.addItem(.separator())
    let opacityItem = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
    let slider = OpacitySliderView(
      value: preferences.opacity, target: self, action: #selector(opacityChanged(_:)))
    opacityControl = slider
    opacityItem.view = slider
    windowMenu.addItem(opacityItem)
    windowMenu.addItem(.separator())
    floatItem = windowMenu.addItem(
      withTitle: "Float on Top", action: #selector(toggleFloat(_:)), keyEquivalent: "")
    windowMenu.addItem(.separator())
    windowMenu.addItem(
      withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowMenu.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowItem.submenu = windowMenu
    windowItem.title = "Window"
    main.addItem(windowItem)

    NSApp.mainMenu = main
    NSApp.windowsMenu = windowMenu
    syncMenuState()
  }

  private func syncMenuState() {
    unifiedItem?.state = preferences.arrangement == .unified ? .on : .off
    perScreenItem?.state = preferences.arrangement == .perScreen ? .on : .off
    floatItem?.state = preferences.floatOnTop ? .on : .off
    opacityControl?.setValue(preferences.opacity)
  }

  @objc private func spaceDidChange() {
    noteSpacesChanged()
  }

  /// Shows every Space immediately, then photographs the current one once
  /// the switch has settled. A layout-only change (a Space was added on a
  /// display you are not looking at) grows the window and does not take a picture.
  /// A current Space that is still blank is photographed again. The animation
  /// often outlasts the first shot.
  private func noteSpacesChanged() {
    guard CGPreflightScreenCaptureAccess() else { return }
    // Screen Recording turning on used to close the setup window on the next poll.
    // The control card stays until it is allowed or skipped.
    guard preferences.permissionSetupComplete else { return }
    let snapshot = SpaceMonitor.snapshot()
    let currentChanged = snapshot.signature != lastCurrentSignature
    let layoutChanged = snapshot.layoutSignature != lastLayoutSignature
    if currentChanged || layoutChanged {
      remember(snapshot)
      log.info(
        "Spaces \(snapshot.layoutSignature, privacy: .public) current \(snapshot.signature, privacy: .public)"
      )
      coordinator.show(pictures: pictures(from: snapshot))
    }
    if currentChanged {
      // Drop a photograph that is still in flight. Its Spaces matched when
      // the shutter opened, and they can match again after a later hop back,
      // which would store the middle Space under the one on screen now.
      generation += 1
      captureInFlight = false
      scheduleCapture()
      return
    }
    guard !captureInFlight, currentPictureMissing(snapshot) else { return }
    guard Date().timeIntervalSince(lastCaptureScheduled) >= 2 else { return }
    scheduleCapture(retry: false)
  }

  private func scheduleCapture(retry: Bool = true) {
    lastCaptureScheduled = Date()
    switchWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.refreshNow(retry: retry)
    }
    switchWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + spaceSettleDelay, execute: work)
  }

  private func remember(_ snapshot: SpaceSnapshot) {
    lastCurrentSignature = snapshot.signature
    lastLayoutSignature = snapshot.layoutSignature
  }

  @objc private func screensDidChange() {
    guard CGPreflightScreenCaptureAccess() else { return }
    // A display change while the control card is up must not swap in the thumbnails.
    guard preferences.permissionSetupComplete else { return }
    screenWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.coordinator.show(pictures: self?.currentPictures() ?? [])
      self?.refreshNow()
    }
    screenWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
  }

  @objc private func screenRecordingGranted() {
    notePermissionChoice()
  }

  private func presentCurrentPictures() {
    let hasRead = CGPreflightScreenCaptureAccess()
    let gate = startupPermission(
      hasRead: hasRead, setupComplete: preferences.permissionSetupComplete)
    preferences.permissionSetupComplete = gate.setupComplete
    if gate.showSetup {
      let hasControl = AXIsProcessTrusted()
      if permissionSetupCanFinish(
        hasRead: hasRead,
        hasControl: hasControl,
        controlSkipped: preferences.controlSkipped
      ) {
        preferences.permissionSetupComplete = true
        coordinator.show(pictures: currentPictures())
        refreshNow()
        return
      }
      coordinator.showPermissionSetup(currentPermissionState())
      return
    }
    coordinator.show(pictures: currentPictures())
    refreshNow()
  }

  private func notePermissionChoice() {
    let hasRead = CGPreflightScreenCaptureAccess()
    if !hasRead {
      preferences.permissionSetupComplete = false
    }
    if permissionSetupCanFinish(
      hasRead: hasRead,
      hasControl: AXIsProcessTrusted(),
      controlSkipped: preferences.controlSkipped
    ) {
      preferences.permissionSetupComplete = true
      coordinator.show(pictures: currentPictures())
      refreshNow()
      return
    }
    coordinator.showPermissionSetup(currentPermissionState())
  }

  private func currentPermissionState() -> PermissionSetupState {
    PermissionSetupState(
      screenRecordingGranted: CGPreflightScreenCaptureAccess(),
      controlGranted: AXIsProcessTrusted(),
      controlSkipped: preferences.controlSkipped
    )
  }

  private func refreshNow(retry: Bool = true) {
    guard CGPreflightScreenCaptureAccess() else {
      preferences.permissionSetupComplete = false
      coordinator.showPermissionIfNeeded(currentPermissionState())
      return
    }
    // The first photograph waits until the control card is allowed or skipped.
    guard preferences.permissionSetupComplete else { return }
    generation += 1
    let ticket = generation
    captureInFlight = true
    lastCaptureScheduled = Date()
    let before = SpaceMonitor.snapshot()
    let excluded = coordinator.excludedWindowIDs
    Task { [weak self] in
      defer {
        if let self, ticket == self.generation {
          self.captureInFlight = false
        }
      }
      guard let self else { return }
      do {
        let included = Set(
          includedDisplayUUIDs(
            among: before.screens.map(\.uuid),
            excluded: self.preferences.excludedDisplayUUIDs
          ).map { $0.lowercased() }
        )
        let targets = before.captureTargets.filter { included.contains($0.uuid.lowercased()) }
        let images = try await ScreenCapturer.capture(targets: targets, excluding: excluded)
        guard ticket == self.generation else { return }
        guard CGPreflightScreenCaptureAccess(), self.preferences.permissionSetupComplete else {
          return
        }
        let after = SpaceMonitor.snapshot()
        guard after.signature == before.signature else {
          // The Space changed while the shutter was open. Show the
          // new row now, and take one more picture after it settles.
          self.remember(after)
          self.coordinator.show(pictures: self.pictures(from: after))
          if retry {
            self.scheduleCapture(retry: false)
          }
          self.log.info("Capture missed a Space change \(after.signature, privacy: .public)")
          return
        }
        for (uuid, image) in images {
          // A display SkyLight cannot name has no Space uuid. Keep that
          // photograph on the display, and do not file it under a Space.
          self.cache.save(
            display: uuid, space: after.spaceUUID(forDisplayUUID: uuid), image: image)
        }
        self.remember(after)
        guard !images.isEmpty else {
          self.log.error("Photograph produced no image")
          self.coordinator.show(pictures: self.pictures(from: after))
          return
        }
        let labels = self.pictures(from: after).map { $0.caption(includingName: true) }
        self.log.info("Photographed \(labels.joined(separator: ", "), privacy: .public)")
        self.coordinator.show(pictures: self.pictures(from: after))
      } catch {
        guard ticket == self.generation else { return }
        if ScreenCapturer.isPermissionDenied(error) {
          self.preferences.permissionSetupComplete = false
          self.coordinator.showPermissionIfNeeded(self.currentPermissionState())
        } else {
          self.log.error("\(error.localizedDescription, privacy: .public)")
        }
      }
    }
  }

  private func currentPictures() -> [DeskPicture] {
    pictures(from: SpaceMonitor.snapshot())
  }

  private func pictures(from snapshot: SpaceSnapshot) -> [DeskPicture] {
    let live = Set(snapshot.displays.flatMap { $0.spaces.map(\.uuid) })
    preferences.retainSpaceNames(stillPresent: live)
    let all = snapshot.deskPictures(image: cachedImage, names: preferences.spaceNames)
    let included = Set(
      includedDisplayUUIDs(
        among: snapshot.screens.map(\.uuid),
        excluded: preferences.excludedDisplayUUIDs
      ).map { $0.lowercased() }
    )
    let filtered = all.filter { included.contains($0.displayUUID.lowercased()) }
    return filtered.isEmpty ? all : filtered
  }

  private func renameSpace(_ uuid: String, to name: String) {
    preferences.setSpaceName(name, for: uuid)
    guard CGPreflightScreenCaptureAccess() else { return }
    coordinator.show(pictures: pictures(from: SpaceMonitor.snapshot()))
  }

  private func currentPictureMissing(_ snapshot: SpaceSnapshot) -> Bool {
    let included = Set(
      includedDisplayUUIDs(
        among: snapshot.screens.map(\.uuid),
        excluded: preferences.excludedDisplayUUIDs
      ).map { $0.lowercased() }
    )
    for screen in snapshot.screens where included.contains(screen.uuid.lowercased()) {
      let space = snapshot.spaceUUID(forDisplayUUID: screen.uuid)
      if cache.image(display: screen.uuid, space: space) == nil {
        return true
      }
    }
    return false
  }

  private func cachedImage(display: String, space: String?) -> CGImage? {
    cache.image(display: display, space: space)
  }
}

/// The About panel prints `Version <marketing> (<build>)` when the two fields differ.
/// Finder's short version already includes the build, as in `1.2.0 (23)`. Passing
/// that whole string as the marketing version makes the panel print the build twice.
func aboutPanelOptions(shortVersion: String, bundleVersion: String) -> [NSApplication
  .AboutPanelOptionKey: Any]
{
  let suffix = " (\(bundleVersion))"
  let marketing: String
  if !bundleVersion.isEmpty, shortVersion.hasSuffix(suffix) {
    marketing = String(shortVersion.dropLast(suffix.count))
  } else {
    marketing = shortVersion
  }
  var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
  if !marketing.isEmpty {
    options[.applicationVersion] = marketing
  }
  if !bundleVersion.isEmpty {
    options[.version] = bundleVersion
  }
  return options
}

final class PictureCache {
  private var images: [String: CGImage] = [:]
  private var order: [String] = []

  func image(display: String, space: String?) -> CGImage? {
    images[key(display, space)]
  }

  func save(display: String, space: String?, image: CGImage) {
    let key = key(display, space)
    images[key] = image
    order.removeAll { $0 == key }
    order.append(key)
    while order.count > 48 {
      images[order.removeFirst()] = nil
    }
  }

  private func key(_ display: String, _ space: String?) -> String {
    "\(display)|\(space ?? "")"
  }
}

final class OpacitySliderView: NSView {
  private let slider = NSSlider()
  private let readout = NSTextField(labelWithString: "")

  init(value: Double, target: AnyObject?, action: Selector?) {
    super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 28))
    let caption = NSTextField(labelWithString: "Opacity")
    caption.font = .menuFont(ofSize: 0)
    caption.frame = NSRect(x: 18, y: 4, width: 58, height: 20)
    readout.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
    readout.alignment = .right
    readout.frame = NSRect(x: 188, y: 5, width: 42, height: 18)
    slider.minValue = Preferences.minimumOpacity
    slider.maxValue = 1
    slider.isContinuous = true
    slider.controlSize = .small
    slider.target = target
    slider.action = action
    slider.frame = NSRect(x: 78, y: 2, width: 106, height: 24)
    addSubview(caption)
    addSubview(slider)
    addSubview(readout)
    setValue(value)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    nil
  }

  func setValue(_ value: Double) {
    slider.doubleValue = value
    readout.stringValue = "\(Int((value * 100).rounded()))%"
  }
}
