import Darwin
import Foundation
import os

/// Loads `CGSMainConnectionID` and `CGSCopyManagedDisplaySpaces` from SkyLight.
///
/// Neither symbol is in the public SDK. The full path is required: `dlopen`
/// of the bare name `SkyLight` does not search PrivateFrameworks. yabai calls
/// the same entry points as `SLSMainConnectionID` and `SLSCopyManagedDisplaySpaces`.
enum SkyLightSpaces {
  private static let log = Logger(subsystem: "com.williamentriken.celeste", category: "space")
  private static let library: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
    RTLD_LAZY
  )

  static func copyManagedDisplaySpaces() -> [[String: Any]] {
    guard let library else {
      log.error("SkyLight failed to load")
      return []
    }
    guard let connectionSymbol = dlsym(library, "CGSMainConnectionID"),
      let copySymbol = dlsym(library, "CGSCopyManagedDisplaySpaces")
    else {
      log.error("CGSCopyManagedDisplaySpaces is missing from SkyLight")
      return []
    }

    typealias ConnectionID = UInt32
    typealias ConnectionFunction = @convention(c) () -> ConnectionID
    typealias CopyFunction = @convention(c) (ConnectionID) -> Unmanaged<CFArray>?

    let connection = unsafeBitCast(connectionSymbol, to: ConnectionFunction.self)
    let copy = unsafeBitCast(copySymbol, to: CopyFunction.self)
    guard let raw = copy(connection())?.takeRetainedValue() else { return [] }

    let list = raw as NSArray
    return list.compactMap { entry -> [String: Any]? in
      guard let dictionary = entry as? NSDictionary else { return nil }
      var result: [String: Any] = [:]
      for (key, value) in dictionary {
        guard let key = key as? String else { continue }
        result[key] = value
      }
      return result
    }
  }
}
