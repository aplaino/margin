import AppKit
import Foundation
import Security

// Moves a Margin that's running from Downloads (or anywhere else) into /Applications, where
// it can update itself and its tool hooks stay put, then relaunches it from there.
enum Mover {
  enum Failure: LocalizedError {
    case copy(String)
    var errorDescription: String? {
      switch self {
      case .copy(let reason): String(localized: "Couldn’t move Margin: \(reason). Drag it into Applications instead.")
      }
    }
  }

  static let destination = URL(fileURLWithPath: "/Applications/Margin.app")

  // Where the app really is when macOS runs a downloaded copy from a temporary location.
  static func original(of url: URL) -> URL {
    typealias Resolve = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
    guard url.path.contains("/AppTranslocation/"),
      let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
      let symbol = dlsym(security, "SecTranslocateCreateOriginalPathForURL")
    else { return url }
    let resolve = unsafeBitCast(symbol, to: Resolve.self)
    return (resolve(url as CFURL, nil)?.takeRetainedValue() as URL?) ?? url
  }

  private static func signatureIntact(_ url: URL) -> Bool {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
    return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess
  }

  @MainActor
  static func moveToApplications() throws {
    let running = Bundle.main.bundleURL
    let source = original(of: running)
    let files = FileManager.default
    // Only an intact Margin is copied, and only an older Margin is replaced.
    guard signatureIntact(running) else { throw Failure.copy("this copy of Margin looks damaged") }
    let existing = (try? destination.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink
    if existing == true { throw Failure.copy("/Applications/Margin.app is a link, not an app") }
    if files.fileExists(atPath: destination.path), Bundle(url: destination)?.bundleIdentifier != Bundle.main.bundleIdentifier {
      throw Failure.copy("something else is already called Margin in Applications")
    }
    // The new copy goes in beside the old one under a temporary name, then takes its place in
    // one step. No Trash involved: trashing over an older Margin already in the Trash failed
    // ("Margin 17-41-24-358 couldn't be opened"), leaving people stuck outside Applications.
    let staging = destination.deletingLastPathComponent()
      .appendingPathComponent(".Margin-\(UUID().uuidString).app")
    do {
      // The copy keeps macOS's quarantine flag, so Gatekeeper checks it like any download.
      try files.copyItem(at: running, to: staging)
      if files.fileExists(atPath: destination.path) {
        _ = try files.replaceItemAt(destination, withItemAt: staging)
      } else {
        try files.moveItem(at: staging, to: destination)
      }
    } catch {
      try? files.removeItem(at: staging)
      throw Failure.copy(error.localizedDescription)
    }
    // The download itself goes to the Trash (only from Downloads, never from anywhere else).
    let downloads = files.urls(for: .downloadsDirectory, in: .userDomainMask).first?.standardizedFileURL.path ?? "/nonexistent"
    if source.standardizedFileURL.path.hasPrefix(downloads + "/") {
      try? files.trashItem(at: source, resultingItemURL: nil)
    }
    relaunch(destination)
  }

  // When moving fails: Applications and this copy of Margin side by side in Finder, to drag.
  @MainActor
  static func showForDragging() {
    let source = original(of: Bundle.main.bundleURL)
    NSWorkspace.shared.open(destination.deletingLastPathComponent())
    NSWorkspace.shared.activateFileViewerSelecting([source])
  }

  // Quits, then opens the app again once this copy (and its margind) have gone.
  @MainActor
  static func relaunch(_ app: URL = Bundle.main.bundleURL) {
    let relaunch = Process()
    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
    relaunch.arguments = ["-c", "sleep 1.5; /usr/bin/open \"$0\"", app.path]
    try? relaunch.run()
    NSApp.terminate(nil)
  }
}
