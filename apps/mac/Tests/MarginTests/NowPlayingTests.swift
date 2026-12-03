import Foundation
import Testing

@testable import Margin

@Suite struct NowPlayingTests {
  let playing: [AnyHashable: Any] = [
    "Player State": "Playing", "Name": "Midnight City", "Artist": "M83", "Album": "Hurry Up, We're Dreaming",
    "Track ID": "spotify:track:6GyFP1nfCDB8lbD2bG0Hq9",
  ]

  @Test func spotifyTrackKeepsItsId() {
    #expect(
      NowPlaying.parse(app: "spotify", playing)
        == Listening(title: "Midnight City", artist: "M83", app: "spotify", spotify: "6GyFP1nfCDB8lbD2bG0Hq9"))
  }

  // Paused or stopped, an ad, or no title: nothing to show.
  @Test func onlyAPlayingTrack() {
    var paused = playing
    paused["Player State"] = "Paused"
    #expect(NowPlaying.parse(app: "spotify", paused) == nil)
    var ad = playing
    ad["Track ID"] = "spotify:ad:000000012c5f1d0000000000"
    #expect(NowPlaying.parse(app: "spotify", ad) == nil)
    var untitled = playing
    untitled["Name"] = "  \u{200B} "
    #expect(NowPlaying.parse(app: "spotify", untitled) == nil)
  }

  // Music has no link, and an odd or local Spotify id is no link either.
  @Test func linksOnlyForSpotifyTracks() {
    #expect(NowPlaying.parse(app: "music", playing)?.spotify == nil)
    var local = playing
    local["Track ID"] = "spotify:local:Artist:Album:Song:215"
    #expect(NowPlaying.parse(app: "spotify", local)?.spotify == nil)
    var episode = playing
    episode["Track ID"] = "spotify:episode:6GyFP1nfCDB8lbD2bG0Hq9"
    #expect(NowPlaying.parse(app: "spotify", episode)?.spotify == nil)
    #expect(Format.spotifyURL("6GyFP1nfCDB8lbD2bG0Hq9")?.absoluteString == "https://open.spotify.com/track/6GyFP1nfCDB8lbD2bG0Hq9")
    #expect(Format.spotifyURL("../../evil.example") == nil)
  }

  // What margind would refuse is cleaned away, and long titles are clipped to what it counts.
  @Test func cleansTitles() {
    #expect(NowPlaying.clean("a\u{202E}b\n") == "ab")
    let long = String(repeating: "🎵", count: 80)
    let clipped = NowPlaying.clean(long)
    #expect((clipped?.utf16.count ?? 0) <= 100)
    #expect(clipped?.hasSuffix("🎵") == true)
  }

  @Test func showsTitleAndArtist() {
    let song = Listening(title: "Midnight City", artist: "M83", app: "spotify", spotify: "6GyFP1nfCDB8lbD2bG0Hq9")
    let text = Format.listening(song)
    #expect(String(text.characters) == "♪ Midnight City — M83")
    #expect(text.runs.first?.link?.host == "open.spotify.com")
    #expect(String(Format.listening(Listening(title: "Untitled", app: "music")).characters) == "♪ Untitled")
  }
}
