import SwiftUI

// What's New: the first time the drawer opens after an update brings a new edition, a page of
// what changed, before anything else; and from Settings → General any time. A fresh install
// never sees it (setup covers the same ground). Bump `edition` and rewrite `items` whenever a
// release has something worth telling people about.
enum WhatsNew {
  static let edition = "2026-12-07"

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
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 12)
      }
      .edgeFade(8)
      Button(action: onDone) {
        Text("Got it").fontWeight(.semibold).foregroundStyle(theme.onAccent)
          .frame(maxWidth: .infinity).padding(.vertical, 9)
          .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.accent))
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.defaultAction)
      .padding(.horizontal, 20).padding(.bottom, 18).padding(.top, 6)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }
}

// An update downloaded while the drawer was open: say so, and install it now on request
// (otherwise it installs as soon as the drawer closes, as before).
struct UpdateReadyBar: View {
  var version: String
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "arrow.down.circle.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
      Text("Margin \(version) is ready").font(theme.caption).lineLimit(1).minimumScaleFactor(0.85)
      Spacer(minLength: 4)
      Button {
        model.updates.installNow()
      } label: {
        Text("Update Now").font(theme.font(11, bold: true)).foregroundStyle(theme.onAccent)
          .padding(.horizontal, 9).padding(.vertical, 3)
          .background(Capsule().fill(theme.accent))
      }
      .buttonStyle(.plain)
      .help("Margin restarts in a moment, right where it was")
    }
    .padding(.horizontal, 14).padding(.vertical, 6)
    .background(theme.accent.opacity(0.12))
  }
}
