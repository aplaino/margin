import Foundation
import Sparkle

// Automatic updates from the Margin server's feed, verified with Margin's EdDSA key.
// Margin rarely quits, so instead of waiting for a quit, a downloaded update installs
// straight away (relaunching Margin) whenever the drawer is closed.
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
  private var controller: SPUStandardUpdaterController?
  private var pendingInstall: (() -> Void)?
  weak var model: AppModel?

  // Only builds with a feed (release builds) update; development builds don't.
  var enabled: Bool { controller != nil }

  override init() {
    super.init()
    guard Launcher.setting("SUFeedURL") != nil else { return }
    controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    // Catch up at launch rather than waiting for the hourly check.
    controller?.updater.checkForUpdatesInBackground()
  }

  func checkNow() {
    controller?.checkForUpdates(nil)
  }

  func checkInBackground() {
    controller?.updater.checkForUpdatesInBackground()
  }

  // Opening the drawer checks too (at most every 5 minutes), so an update shows in its band
  // while you're looking rather than only on the hourly check.
  func drawerOpened() {
    guard let updater = controller?.updater, !updater.sessionInProgress else { return }
    if let last = updater.lastUpdateCheckDate, Date.now.timeIntervalSince(last) < 5 * 60 { return }
    updater.checkForUpdatesInBackground()
  }

  // Called when the drawer closes, to install an update that arrived while it was open.
  func drawerClosed() {
    installNow()
  }

  // Update Now: install the update that's waiting, relaunching Margin.
  func installNow() {
    let install = pendingInstall
    pendingInstall = nil
    model?.updateReady = nil
    model?.updateFound = nil
    install?()
  }

  // Found: it downloads on its own; the band says so meanwhile.
  nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    let version = item.displayVersionString
    MainActor.assumeIsolated { model?.updateFound = version }
  }

  nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
    MainActor.assumeIsolated { model?.updateFound = nil }
  }

  nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
    MainActor.assumeIsolated {
      model?.updateFound = nil
      model?.updateReady = nil
    }
  }

  nonisolated func updater(
    _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
    immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
  ) -> Bool {
    MainActor.assumeIsolated {
      if model?.expanded == true {
        pendingInstall = immediateInstallHandler
        model?.updateReady = item.displayVersionString
      } else {
        immediateInstallHandler()
      }
    }
    return true
  }
}
