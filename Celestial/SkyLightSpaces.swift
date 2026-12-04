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

  /// Removes a user desktop. The symbol is the same call Spaces Manager uses.
  /// Returns false when SkyLight does not export it. A true result means the
  /// call was made, not that the desktop is already gone.
  static func destroySpace(id: UInt64) -> Bool {
    guard id != 0, let library,
      let connectionSymbol = dlsym(library, "CGSMainConnectionID"),
      let destroySymbol = dlsym(library, "CGSSpaceDestroy") ?? dlsym(library, "SLSSpaceDestroy")
    else {
      log.error("CGSSpaceDestroy is missing from SkyLight")
      return false
    }
    typealias ConnectionFunction = @convention(c) () -> Int32
    typealias DestroyFunction = @convention(c) (Int32, UInt64) -> Void
    let connection = unsafeBitCast(connectionSymbol, to: ConnectionFunction.self)
    let destroy = unsafeBitCast(destroySymbol, to: DestroyFunction.self)
    destroy(connection(), id)
    return true
  }
}
