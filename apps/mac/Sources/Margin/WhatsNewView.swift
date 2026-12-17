import SwiftUI

// What's New: the first time the drawer opens after any update, a page of what changed, before
// anything else: the highlights below while their edition is new to you, then every release
// since the one you last saw, each with its changes (the release notes the build carries, the
// same words as on GitHub). From Settings → General any time, with everything. A fresh install
// never sees it (setup covers the same ground). Bump `edition` and rewrite `items` when a
// release has something worth telling people about in their own language.
enum WhatsNew {
  static let edition = "2026-12-07"

  // One release's notes, from ReleaseNotes.json in the app (scripts/release-notes.ts).
  struct Release: Decodable, Identifiable {
    var version: String
    var build: Int
    var date: String
    var changes: [String]
    var id: Int { build }
  }

  static let releases: [Release] = {
    guard let url = Bundle.main.url(forResource: "ReleaseNotes", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [] }
    return (try? JSONDecoder().decode([Release].self, from: data)) ?? []
  }()

  static var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }

  // The releases you haven't seen: newer than the last build you saw, or with no record of one
  // (before this existed), just this one.
  static func unseen(_ releases: [Release], lastSeen: Int?, current: Int) -> [Release] {
    releases.filter { $0.build > (lastSeen ?? current - 1) && $0.build <= current }
  }

  struct Item: Identifiable {
    var symbol: String
    var title: LocalizedStringResource
    var detail: LocalizedStringResource
    var id: String { symbol }
  }

  static let items: [Item] = [
    Item(
      symbol: "person.text.rectangle",
      title: "Friends as cards",
      detail:
        "See whether a friend’s agent is working, asking for approval or waiting on them, with how long. A session left alone for five minutes is just open. Under it, their last 14 days in a line."
    ),
    Item(
      symbol: "globe",
      title: "Global",
      detail:
        "One public room for everyone on Margin, beside Chats. It says plainly that it’s public; your chats with friends stay end-to-end encrypted."
    ),
    Item(
      symbol: "paintpalette",
      title: "Themes that look their names",
      detail: "Midnight is a night sky, Paper has grain, Terminal glows green and Modern Glass is real glass. Settings → Appearance."
    ),
    Item(
      symbol: "music.note",
      title: "Music and project names",
      detail:
        "Choose which players share your song, and give a private project a name friends see instead of “private project”. Settings → Privacy & Security."
    ),
    Item(
      symbol: "person.crop.circle",
      title: "Your profile, one click away",
      detail: "Your picture at the top right opens your profile as friends see it, and a friend request shows as sent at once."
    ),
  ]
}

struct WhatsNewView: View {
  var highlights: Bool
  var releases: [WhatsNew.Release]
  var onDone: () -> Void
  @Environment(\.theme) private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          VStack(alignment: .leading, spacing: 3) {
            Text("What’s New").font(theme.title)
            Text("Margin \(version)").font(theme.caption).foregroundStyle(theme.tertiary)
          }
          if highlights { highlightList }
          ForEach(releases) { release in
            VStack(alignment: .leading, spacing: 5) {
              Text(verbatim: "Margin \(release.version) · \(day(release.date))")
                .font(theme.font(11, bold: true)).foregroundStyle(theme.secondary)
              ForEach(Array(release.changes.enumerated()), id: \.offset) { _, change in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                  Circle().fill(theme.accent).frame(width: 4, height: 4).offset(y: -2)
                  Text(verbatim: change).font(theme.small).foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                }
              }
            }
          }
        }
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 12)
      }
      .edgeFade(8)
      Button(action: onDone) {
        Text("Got it").fontWeight(.semibold).foregroundStyle(theme.onAccent)
          .frame(maxWidth: .infinity).padding(.vertical, 9)
          .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.accent))
      }
      .buttonStyle(.hoverLift)
      .keyboardShortcut(.defaultAction)
      .padding(.horizontal, 20).padding(.bottom, 18).padding(.top, 6)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  // "Dec 8", in the language's own style.
  private func day(_ date: String) -> String {
    guard let parsed = try? Date(date + "T12:00:00Z", strategy: .iso8601) else { return date }
    return parsed.formatted(.dateTime.month(.abbreviated).day())
  }

  @ViewBuilder private var highlightList: some View {
    ForEach(WhatsNew.items) { item in
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: item.symbol).font(theme.font(15)).foregroundStyle(theme.accent)
          .frame(width: 22)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(item.title).font(theme.font(13, bold: true))
          Text(item.detail).font(theme.small).foregroundStyle(theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }
}

// An update found while the drawer is open: downloading, then ready, with Update Now to install
// it at once (otherwise it installs as soon as the drawer closes).
struct UpdateReadyBar: View {
  var version: String
  var ready: Bool
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    HStack(spacing: 8) {
      if ready {
        Image(systemName: "arrow.down.circle.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
        Text("Margin \(version) is ready").font(theme.caption).lineLimit(1).minimumScaleFactor(0.85)
      } else {
        ProgressView().controlSize(.mini)
        Text("Downloading Margin \(version)…").font(theme.caption).foregroundStyle(theme.secondary)
          .lineLimit(1).minimumScaleFactor(0.85)
      }
      Spacer(minLength: 4)
      if ready { updateNow }
    }
    .padding(.horizontal, 14).padding(.vertical, 6)
    .background(theme.accent.opacity(0.12))
  }

  private var updateNow: some View {
    Button {
      model.updates.installNow()
    } label: {
      Text("Update Now").font(theme.font(11, bold: true)).foregroundStyle(theme.onAccent)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(Capsule().fill(theme.accent))
    }
    .buttonStyle(.hoverLift)
    .help("Margin restarts in a moment, right where it was")
  }
}
