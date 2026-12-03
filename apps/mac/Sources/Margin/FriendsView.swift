import SwiftUI

struct FriendsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    TimelineView(.everyMinute) { context in
      ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          if model.friends.isEmpty {
            empty("No friends yet", action: "Find friends on Margin, or add someone by their GitHub handle") {
              model.tab = .add
            }
          } else {
            if model.onlineFriends.isEmpty {
              Text("Nobody’s online right now").font(theme.small).foregroundStyle(theme.secondary)
                .padding(.horizontal, 8).padding(.vertical, 10)
            }
            ForEach(model.onlineFriends) { friend in
              FriendRow(friend: friend, now: context.date).id(friend.handle)
            }
            if !model.offlineFriends.isEmpty {
              SectionLabel("Offline").padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 4)
              ForEach(model.offlineFriends) { friend in
                OfflineRow(friend: friend, now: context.date).id(friend.handle)
              }
            }
          }
        }
        .padding(8)
      }
      .edgeFade(8)
      .onChange(of: model.selected) {
        if let selected = model.selected { proxy.scrollTo(selected) }
      }
      }
    }
  }

  private func empty(
    _ title: LocalizedStringResource, action: LocalizedStringResource, perform: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(theme.bodyBold)
      Button(action: perform) { Text(action) }.buttonStyle(.link).font(theme.small)
    }
    .padding(8)
  }
}

struct FriendRow: View {
  var friend: Friend
  var now: Date
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var hovering = false
  private var selected: Bool { model.keyboardNav && model.selected == friend.handle }

  var body: some View {
    Button {
      model.openProfile(friend.handle)
    } label: {
      HStack(alignment: .top, spacing: 9) {
        dot.padding(.top, 5)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(friend.displayName).font(theme.bodyBold).lineLimit(1)
            Spacer(minLength: 4)
            if let tokens = friend.presence.tokens {
              Text(Format.tokens(tokens)).font(theme.mono).foregroundStyle(theme.secondary)
            }
          }
          Text(Format.whatText(friend.presence)).font(theme.small).foregroundStyle(theme.secondary)
            .tint(theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
          if let song = friend.presence.listening, friend.presence.status != "offline" {
            Text(Format.listening(song)).font(theme.small).foregroundStyle(theme.secondary)
              .tint(theme.secondary)
              .lineLimit(1)
          }
          let detail = Format.detail(friend.presence, now: now)
          if !detail.isEmpty {
            Text(detail).font(theme.mono).foregroundStyle(theme.tertiary)
              .fixedSize(horizontal: false, vertical: true)
          }
          let stats = Format.stats(friend.presence)
          if !stats.isEmpty {
            Text(stats).font(theme.mono).foregroundStyle(theme.tertiary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 7)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: theme.nested(8)).fill(hovering || selected ? theme.hover : .clear))
      .overlay(RoundedRectangle(cornerRadius: theme.nested(8)).strokeBorder(selected ? theme.accent : .clear, lineWidth: 1.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel("\(friend.displayName), \(Format.what(friend.presence))")
    .modifier(RepoLinkAction(presence: friend.presence))
    .modifier(SongLinkAction(presence: friend.presence))
  }

  private var dot: some View {
    PresenceDot(status: friend.presence.status, size: theme.rowDot)
  }
}

struct OfflineRow: View {
  var friend: Friend
  var now: Date
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    Button {
      model.openProfile(friend.handle)
    } label: {
      HStack(spacing: 9) {
        PresenceDot(.offline, size: theme.rowDot - 1)
        Text(friend.displayName).lineLimit(1)
        Spacer(minLength: 4)
        if let tokens = friend.presence.tokens {
          Text(Format.tokens(tokens)).font(theme.mono)
        }
        let ago = Format.ago(friend.lastSeenAt, now: now)
        if !ago.isEmpty { Text("· \(ago)").font(theme.caption) }
      }
      .font(theme.font(12))
      .foregroundStyle(theme.secondary)
      .padding(.horizontal, 8).padding(.vertical, 4)
      .background(
        RoundedRectangle(cornerRadius: theme.nested(8))
          .strokeBorder(model.keyboardNav && model.selected == friend.handle ? theme.accent : .clear, lineWidth: 1.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

// A public repo in someone's activity opens on GitHub, for VoiceOver too.
// VoiceOver's way to the Spotify link in "♪ Song — Artist".
struct SongLinkAction: ViewModifier {
  var presence: Presence?
  @Environment(\.openURL) private var openURL

  func body(content: Content) -> some View {
    if presence?.status != "offline", let song = presence?.listening, let url = Format.spotifyURL(song.spotify) {
      content.accessibilityAction(named: Text("Open \(song.title) in Spotify")) { openURL(url) }
    } else {
      content
    }
  }
}

struct RepoLinkAction: ViewModifier {
  var presence: Presence?
  @Environment(\.openURL) private var openURL

  func body(content: Content) -> some View {
    if let repo = presence?.activity?.project?.repo, presence?.activity?.project?.visibility == "public",
      let url = Format.githubURL(repo)
    {
      content.accessibilityAction(named: Text("Open \(repo) on GitHub")) { openURL(url) }
    } else {
      content
    }
  }
}
