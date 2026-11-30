import CoreGraphics
import Foundation
import ScreenCaptureKit
import os

/// Photographs each display at thumbnail size.
///
/// `SCStreamConfiguration` defaults to 1920×1080 on macOS. The width and height
/// below are set on purpose, or a wide display would come back cropped to 16:9.
enum ScreenCapturer {
  private static let log = Logger(subsystem: "com.williamentriken.celeste", category: "capture")
  /// Longest edge of a stored thumbnail, in pixels. The window is small and
  /// resizable; this is enough to enlarge a step without keeping a full desktop.
  static let maxPixelEdge = 960

  static func capture(targets: [CaptureTarget], excluding windowIDs: [CGWindowID]) async throws
    -> [String: CGImage]
  {
    var content = try await SCShareableContent.current
    if content.displays.isEmpty {
      // An empty list here is a miss, not a permission error. One more
      // read is enough when the miss lines up with a Space change.
      try await Task.sleep(nanoseconds: 200_000_000)
      content = try await SCShareableContent.current
    }
    let excluded = content.windows.filter { windowIDs.contains($0.windowID) }
    var images: [String: CGImage] = [:]
    for target in targets {
      guard let display = display(for: target, in: content, targetCount: targets.count) else {
        let ids = content.displays.map { String($0.displayID) }.joined(separator: ",")
        log.error(
          "No capture source for display \(target.displayID, privacy: .public). ScreenCaptureKit displays: \(ids, privacy: .public)"
        )
        continue
      }
      // The panels join every Space. Leave them out, or the thumbnail contains itself.
      let filter = SCContentFilter(display: display, excludingWindows: excluded)
      let configuration = SCStreamConfiguration()
      let size = thumbnailPixelSize(target.pixelSize)
      configuration.width = size.width
      configuration.height = size.height
      configuration.showsCursor = true
      configuration.scalesToFit = true
      configuration.preservesAspectRatio = true
      configuration.capturesAudio = false
      do {
        images[target.uuid] = try await captureImage(filter: filter, configuration: configuration)
      } catch {
        log.error(
          "Display \(target.displayID, privacy: .public) \(error.localizedDescription, privacy: .public)"
        )
        if isPermissionDenied(error) { throw error }
      }
    }
    return images
  }

  static func isPermissionDenied(_ error: Error) -> Bool {
    let nsError = error as NSError
    return nsError.domain == SCStreamErrorDomain
      && nsError.code == SCStreamError.userDeclined.rawValue
  }

  /// `SCShareableContent` sometimes omits the built-in display's
  /// `CGDirectDisplayID` for a call and still returns that panel. With one
  /// display on each side, that panel is the one to photograph. Otherwise
  /// the point size is the match.
  private static func display(
    for target: CaptureTarget, in content: SCShareableContent, targetCount: Int
  ) -> SCDisplay? {
    for display in content.displays {
      if display.displayID == target.displayID {
        return display
      }
    }
    if content.displays.count == 1, targetCount == 1 {
      return content.displays[0]
    }
    let width = Int(target.pointSize.width.rounded())
    let height = Int(target.pointSize.height.rounded())
    for display in content.displays {
      if display.width == width, display.height == height {
        return display
      }
    }
    return nil
  }

  static func thumbnailPixelSize(_ pixels: CGSize) -> (width: Int, height: Int) {
    let longEdge = max(pixels.width, pixels.height)
    let scale = longEdge > 0 ? min(1, Double(maxPixelEdge) / Double(longEdge)) : 1
    return (
      width: max(1, Int((Double(pixels.width) * scale).rounded())),
      height: max(1, Int((Double(pixels.height) * scale).rounded()))
    )
  }

  private static func captureImage(filter: SCContentFilter, configuration: SCStreamConfiguration)
    async throws -> CGImage
  {
    try await withCheckedThrowingContinuation { continuation in
      SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
        image, error in
        if let image {
          continuation.resume(returning: image)
        } else {
          continuation.resume(throwing: error ?? CaptureFailure.noImage)
        }
      }
    }
  }
}

private enum CaptureFailure: LocalizedError {
  case noImage

  var errorDescription: String? { "ScreenCaptureKit returned no image." }
}
