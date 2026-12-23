import FlutterMacOS
import Foundation

/// The Trash. Dart side: `HostBin` in `lib/src/native/recycle_bin_io.dart`.
///
/// `FileManager.trashItem` never deletes anything for good: where there is no
/// Trash it throws, and Dart asks the user. Under the App Sandbox it works for
/// what is inside a folder that the user opened.
///
/// Dart sends one absolute path that it has checked. It is never a pattern, and
/// this file adds nothing to it.
enum RecycleBinChannel {
  private static let queue = DispatchQueue(label: "airclone.bin", qos: .userInitiated)

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "airclone/bin", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let path = call.arguments as? String, path.hasPrefix("/"), path != "/" else {
        result(FlutterError(code: "failed", message: "This item has no usable name.", details: nil))
        return
      }
      // A disk can take its time, a network one a minute.
      queue.async {
        let answer: Any?
        switch call.method {
        case "whyNot": answer = whyNot(path)
        case "put": answer = put(path)
        default: answer = FlutterMethodNotImplemented
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  /// Why `path` cannot go to the Trash, or nil when it can.
  private static func whyNot(_ path: String) -> String? {
    let none = "This place has no Trash."
    // The folder, not the item: a link would be asked about what it leads to.
    let folder = URL(fileURLWithPath: path, isDirectory: false).deletingLastPathComponent()
    guard
      let volume = try? folder.resourceValues(forKeys: [
        .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsReadOnlyKey,
      ])
    else { return none }
    if volume.volumeIsReadOnly == true { return "This place is read-only." }
    // The disk of the Mac always has one. In the sandbox the question below can
    // be refused for it.
    if volume.volumeIsLocal == true && volume.volumeIsInternal == true { return nil }
    let trash = try? FileManager.default.url(
      for: .trashDirectory, in: .userDomainMask, appropriateFor: folder, create: false)
    return trash == nil ? none : nil
  }

  /// Nil when it is in the Trash now.
  private static func put(_ path: String) -> FlutterError? {
    do {
      try FileManager.default.trashItem(
        at: URL(fileURLWithPath: path, isDirectory: false), resultingItemURL: nil)
      return nil
    } catch let error as NSError {
      // These stand in the way of deleting it too. Everything else is a Trash
      // that does not take it, and leads to the question.
      let failed: String?
      switch (error.domain, error.code) {
      case (NSCocoaErrorDomain, NSFileNoSuchFileError), (NSCocoaErrorDomain, NSFileReadNoSuchFileError):
        failed = "It is not there any more."
      case (NSCocoaErrorDomain, NSFileWriteNoPermissionError):
        failed = "You do not have permission to delete it."
      case (NSCocoaErrorDomain, NSFileWriteVolumeReadOnlyError):
        failed = "This place is read-only."
      case (NSCocoaErrorDomain, NSFileLockingError):
        failed = "Another program is using it."
      default:
        failed = nil
      }
      return FlutterError(
        code: failed == nil ? "refused" : "failed",
        message: failed ?? "The Trash did not take it.", details: nil)
    }
  }
}
