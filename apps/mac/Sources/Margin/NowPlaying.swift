import AppKit

// What Spotify or Music is playing, from the notification each app posts on its own when a
// track starts, pauses or stops. Margin never asks either app anything, so there's no
// permission to give and neither is ever launched; the cost is that after Margin starts, it
// knows only from the next change on. A pause, a stop or quitting the app clears it.
@MainActor final class NowPlaying {
  static let spotify = Notification.Name("com.spotify.client.PlaybackStateChanged")
  static let music = Notification.Name("com.apple.Music.playerInfo")
  private static let apps = ["com.spotify.client": "spotify", "com.apple.Music": "music"]

  private(set) var current: Listening?
  // Which app `current` came from, so pausing the other one doesn't clear it.
  private var source: String?
  var onChange: ((Listening?) -> Void)?

  func start() {
    let center = DistributedNotificationCenter.default()
    for (name, app) in [(Self.spotify, "spotify"), (Self.music, "music")] {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
        let next = Self.parse(app: app, note.userInfo ?? [:])
        MainActor.assumeIsolated { self?.update(app, next) }
      }
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      let quit = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
      MainActor.assumeIsolated {
        if let app = quit.flatMap({ Self.apps[$0] }) { self?.update(app, nil) }
      }
    }
  }

  private func update(_ app: String, _ next: Listening?) {
    if let next {
      guard next != current else { return }
      current = next
      source = app
    } else {
      guard source == app else { return }
      current = nil
      source = nil
    }
    onChange?(current)
  }

  // A playing track as friends may see it: title, artist, the app, and a Spotify track's id.
  // Paused or stopped, a Spotify ad, or no title: nothing.
  nonisolated static func parse(app: String, _ info: [AnyHashable: Any]) -> Listening? {
    guard info["Player State"] as? String == "Playing" else { return nil }
    let id = info["Track ID"] as? String ?? ""
    if app == "spotify", id.hasPrefix("spotify:ad:") { return nil }
    guard let title = clean(info["Name"] as? String) else { return nil }
    var spotify: String?
    if app == "spotify", let match = id.wholeMatch(of: #/spotify:track:([0-9A-Za-z]{22})/#) {
      spotify = String(match.1)
    }
    return Listening(title: title, artist: clean(info["Artist"] as? String), app: app, spotify: spotify)
  }

  // Without control or invisible formatting characters (margind refuses them), trimmed, and at
  // most 100 UTF-16 units, the length margind counts.
  nonisolated static func clean(_ text: String?) -> String? {
    guard let text else { return nil }
    let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
    var out = String(String.UnicodeScalarView(text.unicodeScalars.filter { !hidden.contains($0.properties.generalCategory) }))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    while out.utf16.count > 100 { out.removeLast() }
    out = out.trimmingCharacters(in: .whitespacesAndNewlines)
    return out.isEmpty ? nil : out
  }
}
