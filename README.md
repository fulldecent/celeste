# Celeste

[![Build and test](https://github.com/fulldecent/celeste/actions/workflows/build-test.yml/badge.svg)](https://github.com/fulldecent/celeste/actions/workflows/build-test.yml) [![Lint](https://github.com/fulldecent/celeste/actions/workflows/lint.yml/badge.svg)](https://github.com/fulldecent/celeste/actions/workflows/lint.yml)

Celeste keeps a small picture of every Space in one utility window. Click a picture to switch to that Space. Double-click a picture to rename it, without switching.

![Celeste showing four Spaces](screenshot.png)

## Installation

You need macOS 14 or later. Download [Celeste.zip](https://github.com/fulldecent/celeste/releases/latest) from the latest release, unzip it, and move `Celeste.app` into `/Applications`. The zip is signed with a Developer ID certificate and notarized. Open Celeste from Applications. Celeste checks that release for a newer build. Celeste → Check for Updates… looks immediately. A copy that does not yet contain that command stays on the version you installed.

The first launch opens one window with two cards. The card titled “Read the screen” is required. Celeste photographs each display, so that permission has to be on. Choose Allow Screen Recording, quit Celeste, and open it again. macOS records Screen Recording against the app's code signature. A rebuild that changes the signature is a different app to that database, and the prompt comes back. The setting lives in System Settings → Privacy & Security → Screen Recording. The card titled “Control the screen” is optional. Turning Screen Recording on leaves that window open. Choose Allow Control to let a click switch Spaces, or choose Skip, and only then do the thumbnails show. A wide window puts the required card on the left. A tall window puts it on top. Turning Screen Recording off later clears that setup, and both cards come back. Closing the window quits Celeste. The setup is still unfinished, so the next launch opens these cards again.

## The window

The window uses [`NSWindow.StyleMask.utilityWindow`](https://developer.apple.com/documentation/appkit/nswindow/stylemask-swift.struct/utilitywindow), the system chrome with the smaller title bar. Drag any edge. The window keeps the size you give it, at any aspect ratio. Each cell keeps the aspect ratio of its display, and the cells grow until they fill the window. A wide window stays one row. A taller window wraps that row, first Space at the top left, and a short last row stays under the first cell. A larger display keeps larger cells. The window opens at the shape of the arrangement. Adding or removing a Space leaves the frame where you put it, and the cells reflow inside it. The green button enters full screen on the display the window is already on. Option-click still zooms. A utility title bar cannot itself be a full-screen Space, so the button drops that bar first. Move the window onto the display you want first. The title bar hides until the pointer touches the top edge, and the cells use the whole display. Leaving full screen restores the thin title bar, the previous size, and the window joins every Space again.

Every Space on a display is a cell, in Mission Control order. The current Space stays bright, with a thick colored border and a white inner line. The others are darkened. A Space you have not visited since Celeste launched shows a question mark and its name. Hold the pointer on that cell and it says “Switch to this Space to get the first screenshot”. Screen Recording can photograph only the Space that is on the display, so the others keep the last picture Celeste took there.

Click a cell to switch to that Space. The switch waits briefly, so a second click can cancel it. The click posts the same horizontal swipe a trackpad uses, one Space at a time, in the order of the row. A cell several places away walks through the Spaces between it and the one you clicked, including a full-screen Space that sits in the row. If control was skipped, that click asks for Accessibility permission. That permission is recorded against the app's signature, same as Screen Recording. A drag on the picture still moves the window. The click does not activate Celeste, so the menu bar stays with the app you were using. A cell for a display the pointer is not on moves the pointer to that display for the swipe, then puts it back.

Double-click any Space to rename it. That gesture does not switch to the Space. A text field takes the place of the name at the bottom of that cell. On the mini window the menu bar stays with the app you were using. In full screen, Celeste takes the keyboard so the letters do not go to a window on another display. Press Return to keep the name. Press Escape to leave the old one. An empty name returns to `Desktop 2` or `Full Screen`. Celeste stores the name for that Space for 96 hours after you quit, and the cell shows that text. A Space that no longer exists loses its saved name. In the unified window a generated name keeps the display in front, as in `LG UltraFine · Desktop 2`. A name you type replaces that whole line.

In the unified window, each display is its own group. The groups stack from bottom to top, or sit in a row from left to right, whichever makes the cells larger in that window. The lower display stays at the bottom when the groups stack, and on the left when they sit in a row. The line between groups runs to the edges of the window: across, when the groups are stacked, and from top to bottom when they sit in a row. On a white field the line is dark. On a black field it is light. On gray it uses the accent color. The rows in a group share one left edge. With one window per screen, each window holds that display's Spaces. The title bar names the display, and the cells name the Spaces.

The window joins every Space (`canJoinAllSpaces`) and stays on its display while you switch. Clicking it does not take focus from the app you are typing in, and it does not take the menu bar. Right-click a Space for Rename and Close. Close removes that desktop when the display has another one, and the windows on it move to another desktop. A full-screen Space is not closed from here. Right-click the area around the Spaces for the settings, and for New Space on the display under the pointer. New Space opens Mission Control long enough to press Add Desktop. The Dock menu has the settings. It does not have New Space.

Closing the last window quits Celeste. With one window per screen, a window that is still open keeps the app running.

## Menus

Celeste is a normal Dock app (`LSUIElement` is false, and the activation policy is `.regular`). Right-click a Space for Rename and Close. Right-click the area around the Spaces for the settings, including New Space. The panel's style mask includes `.nonactivatingPanel`, so that click does not activate Celeste and the menu bar stays with the app you are using.

The Dock icon's menu has the settings. It does not include New Space, Rename, Close, or the opacity slider. The menu bar menus are there when Celeste is the active app, which a click on the Dock icon does.

- **Unified Window.** One window. Each display is a row of its Spaces.
- **One Window per Screen.** One window on each display, holding that display's Spaces.
- **New Space.** On the menu for the area around the Spaces. Adds a desktop on the display under the pointer. The Dock menu does not include it.
- **Rename.** On the menu for a Space. The same edit as a double-click.
- **Close.** On that same menu. Removes that desktop when another desktop remains on the display.
- **Opacity.** A slider from 20% to 100%, on the menu for the area around the Spaces and on the Window menu. The Dock menu does not show the slider. Below 20% the window is still on screen and hard to find.
- **Float on Top.** On uses `NSWindow.Level.floating`. Off uses `NSWindow.Level.normal`.
- **Label Size.** Small, Medium, or Large, on the right-click menu and the Dock menu. Small is 11 pt. Medium is 16 pt. Large is 22 pt. The name hides when the cell is too short for the size you picked.
- **Background Color.** White, Black, Gray, or Select Color…, on the same two menus. White is the field behind the thumbnails. Select Color… opens the color panel. The welcome cards stay on a white field, in the light appearance, so their text stays readable when the thumbnails are black and when macOS is dark.
- **Displays.** On those same menus, and only when more than one display is attached. Each display is its own check item. Unchecking a display drops it from the window. The last display that is still checked stays on.
- **About Celeste.**
- **Quit Celeste.** On the right-click menu. The Dock menu does not add Quit. The Dock already has one. That is the contract of [`applicationDockMenu(_:)`](https://developer.apple.com/documentation/appkit/nsapplicationdelegate/applicationdockmenu(_:)).

## Which Space

[`NSWorkspace.activeSpaceDidChangeNotification`](https://developer.apple.com/documentation/appkit/nsworkspace/activespacedidchangenotification) is the public notification that a Space changed. Observe it on `NSWorkspace.shared.notificationCenter`. The default center stays silent, which is the usual reason a first attempt looks like the notification never fires ([Stack Overflow](https://stackoverflow.com/questions/56435064/how-to-detect-when-user-changes-spaces-on-macos)). The notification names the fact of a change. It does not name the Space.

The Space id comes from the private SkyLight symbols `CGSMainConnectionID` and `CGSCopyManagedDisplaySpaces`, loaded with `dlopen` and `dlsym`. They are not in the public SDK. The full framework path is required, because `dlopen` of the bare name `SkyLight` does not search PrivateFrameworks. yabai calls the same entry points (`SLSCopyManagedDisplaySpaces`) in [`src/display.c`](https://github.com/koekeishiya/yabai/blob/master/src/display.c). The Hammerspoon module [`hs._asm.undocumented.spaces`](https://github.com/asmagill/hs._asm.undocumented.spaces) documents the dictionary.

On macOS 26.6 the result is one dictionary per display:

| Key | Meaning |
| --- | --- |
| `Display Identifier` | Display UUID from `CGDisplayCreateUUIDFromDisplayID`. Older systems send the string `Main` for the primary display. Celeste accepts both. |
| `Spaces` | Every Space on that display. Each has `uuid`, `ManagedSpaceID`, and `type`. |
| `Current Space` | The Space on screen now. |

`type` 0 is a desktop. `type` 4 is a full-screen Space. yabai uses those same two values in [`src/space.c`](https://github.com/koekeishiya/yabai/blob/master/src/space.c). Desktop numbers follow the order of the type-0 entries, so a full-screen Space does not consume a desktop number. The caption reads `Desktop 2` or `Full Screen`. Each display has its own current Space, which is what you get when Displays have separate Spaces.

The notification is posted when the switch starts, and it does not name the Space. Celeste reads the Space list when the notification arrives, and again twice a second. The timed read is what adds a new cell when a Space is created, and what updates the window when the notification's first read still shows the previous Space. The picture is taken 0.45 seconds after the current Space id changes, so the shot is the Space you landed on. A shot whose id changed while the shutter was open is thrown away, and Celeste takes another. It keeps trying while the Space you are on has no picture. The last picture of a Space is shown immediately when you return to it, and replaced when the new photograph arrives.

## The photograph

[`SCScreenshotManager.captureImage(contentFilter:configuration:completionHandler:)`](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager), available since macOS 14. The filter is the whole display, including the desktop and the Dock, minus Celeste's own windows. Those windows sit on every Space, and a photograph that includes them is a picture of the thumbnail.

`SCStreamConfiguration` defaults to 1920×1080 on macOS. Celeste sets the size. The long edge is at most 960 pixels.

## Private API

The app is not sandboxed. A sandboxed process cannot call `CGSCopyManagedDisplaySpaces`, and the Mac App Store will not take this binary. Apple can change the dictionary. A display Celeste cannot identify is still photographed. The caption then uses the display name alone.

Switching posts the swipe described above. `SLSManagedDisplaySetCurrentSpace` changes the current Space id, and on macOS 27.2 the windows stay on the desktop that was already showing. The swipe is two `CGEvent`s posted to the session tap: a Dock-control event, then the companion gesture event. macOS 27 reads a serialized IOHID queue from field 4205 of the Dock event. Earlier systems take the Dock fields without that queue. Accessibility permission is what lets the events through.

Close calls `CGSSpaceDestroy` with the Space's `id64`. When the desktop is still there afterward, Celeste opens Mission Control and uses the remove action on that desktop. New Space has no matching call from this process. It sends `com.apple.expose.awake` and presses the Add Desktop button in Mission Control. On macOS 27 that button is an accessibility element of WindowManager. Earlier systems keep it under the Dock. Accessibility permission is required for New Space and for that remove action.

The bundle id is `com.williamentriken.celeste`. The Xcode project, scheme, source folder, and Swift module stay `Celestial`. The built product is `Celeste.app`.

## Development

Thank you for taking an interest in improving Celeste.

Work from the project directory. The window is in [Celestial/ThumbnailPanel.swift](Celestial/ThumbnailPanel.swift) and [Celestial/WindowCoordinator.swift](Celestial/WindowCoordinator.swift). The Space list is in [Celestial/SkyLightSpaces.swift](Celestial/SkyLightSpaces.swift).

You will need a Mac with Xcode 27 or later. The deployment target is macOS 14.0. GitHub Actions uses the `xcode-27` runner.

### Testing

All project updates that we release must conform to our test suite. GitHub Actions runs the checks on pull requests, and again from the release workflow on `main`. You can run them locally before sending proposed changes.

Format the Swift files, then test:

```sh
swift format format --in-place --recursive Celestial CelestialTests
xcodebuild test \
  -project Celestial.xcodeproj \
  -scheme Celestial \
  -configuration Debug \
  -derivedDataPath build \
  -destination 'platform=macOS'
```

`xcrun swift test` builds a Swift package. This repository is an Xcode app, so the command is `xcodebuild test`. The tests cover the Space dictionary and the window chrome. They do not take a screenshot.

With an actively maintained version of Node.js installed, correct other formatting issues before sending proposed changes:

```sh
npx prettier@latest --check . --write
npx markdownlint-cli@latest "**/*.md" --fix
```

A local Release build, still ad-hoc signed, is:

```sh
xcodebuild \
  -project Celestial.xcodeproj \
  -scheme Celestial \
  -configuration Release \
  -derivedDataPath build \
  build
open build/Build/Products/Release/Celeste.app
```

That build advances [BuildNumber.txt](BuildNumber.txt) and writes the number into Finder's Version field. The signed release build is [scripts/build.sh](scripts/build.sh). It does not use that file when `CELESTE_BUILD_NUMBER` is set.

### Releasing

Use `fix:`, `feat:` or `BREAKING CHANGE:` in your commit messages. This triggers our bot to make a release draft pull request. `ci:` and `chore:` do not. Merging that pull request is what ships a new GitHub release. You do not edit [VERSION](VERSION) or the marketing version by hand.

Every push to `main` runs the tests. When a Release Please pull request merges, that push builds a universal app, signs it, notarizes it, and publishes `Celeste.zip`. The steps and the repository secrets are in [RELEASE.md](RELEASE.md).

Release Please opens its pull request as `github-actions`. GitHub holds the checks on that pull request until a person approves the workflow run. Approving it lets the checks run. Merging it is still a separate step.

To force the next release number, put `Release-As: 1.2.3` in the commit message footer.

#### Setup

1. GitHub repo > Settings > General > Releases > Enable release immutability.
1. GitHub repo > Settings > Actions > General > Workflow permissions: Read and write permissions. Check "Allow GitHub Actions to create and approve pull requests".
1. Sign the Apple Developer Program agreement. Notarization fails until it is in effect.
1. Repository secrets, named in [RELEASE.md](RELEASE.md):

   - `APP_STORE_CONNECT_KEY_ID`
   - `APP_STORE_CONNECT_ISSUER_ID`
   - `APP_STORE_CONNECT_KEY`
   - `DEVELOPER_ID_APPLICATION_P12`
   - `DEVELOPER_ID_APPLICATION_P12_PASSWORD`

   `base64 < developer-id.p12` is the value of `DEVELOPER_ID_APPLICATION_P12`. The certificate common name is `Developer ID Application: William Entriken (8Q693ZG5RN)`.

### Maintenance

The project administrator completes these maintenance tasks each month. If they are 3+ months late, please remind them or send your own issue/pull request.

1. Review the runner in [.github/workflows/build-test.yml](.github/workflows/build-test.yml). The job uses the GitHub-hosted `xcode-27` image. The image contents are in the [Xcode 27 runner readme](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md).
1. Review external actions in [.github/workflows](.github/workflows). GitHub-supported actions (under the actions/ organization) may require only cursory review.

## Project scope

We are people who want one picture of every Space, on the Mac they already use, without giving the window a thick title bar.

Celeste shows those pictures and switches Spaces. The repository's other job is the build, the test, and the notarized download.

We specifically will not add a sandboxed Mac App Store build. The Space list comes from `CGSCopyManagedDisplaySpaces`, and a sandboxed process cannot call it. We will not add an iOS target. This is a Mac app.

## References

1. We use title case only for proper nouns, including the name of our project, and for the menu titles that match the Apple Human Interface Guidelines.
1. This project is built based on [best practices documented in project-template](https://github.com/fulldecent/project-template), release 1.4.1.
1. Continuous integration follows [swift-app-template](https://github.com/fulldecent/swift-app-template), release 1.1.0: a build-and-test workflow, a lint workflow, and a release workflow that uses Release Please. The test command is `xcodebuild` on macOS, because this app has no iOS target. The template's App Store upload uses fastlane. This repository does not. Celeste cannot be sandboxed, so there is no TestFlight lane to copy, and the project does not take a Ruby dependency for a lane it cannot run.
1. Signing, notarization, stapling, and the two-statement attestation follow [corelocationcli](https://github.com/fulldecent/corelocationcli), release 4.0.9. The delta is the Xcode build and the build number inside `CFBundleShortVersionString`. Finder Get Info shows that string. `CFBundleVersion` stays the plain build number Sparkle compares. The About panel is given the marketing version and that build as separate fields, so it prints the build once.
1. Swift ignore rules come from [GitHub's Swift gitignore](https://github.com/github/gitignore/blob/main/Swift.gitignore) and [Xcode gitignore](https://github.com/github/gitignore/blob/main/Global/Xcode.gitignore).
1. This project is released under the [MIT license](LICENSE.md).
