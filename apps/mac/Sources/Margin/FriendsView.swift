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
    .safeAreaInset(edge: .bottom, spacing: 0) { sharing }
  }

  // The song friends see now, so sharing it is never a surprise; Settings is where it's turned off.
  @ViewBuilder private var sharing: some View {
    if let song = model.sharedSong {
      Button {
        model.tab = .settings
        model.settingsPage = .privacy
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Image(systemName: "music.note").imageScale(.small)
          Text("Friends see: \(song.artist.map { "\(song.title) — \($0)" } ?? song.title)")
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
        .font(theme.caption).foregroundStyle(theme.secondary)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .contentShape(Rectangle())
      }
      .buttonStyle(.hoverFill)
      .overlay(alignment: .top) { Divider().overlay(theme.divider) }
      .accessibilityHint(Text("Opens Privacy & Security, where music sharing is set"))
    }
  }

  private func empty(
    _ title: LocalizedStringResource, action: LocalizedStringResource, perform: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(theme.bodyBold)
      Button(action: perform) { Text(action) }.buttonStyle(.hoverLink).font(theme.small)
    }
    .padding(8)
  }
}

// A friend in a tool, laid out like an activity card: who and their token total, where their
// agent's turn is and in what project, the tool line, their song, and a glance at their last
// 14 days. Idle and quiet friends need fewer lines.
struct FriendRow: View {
  var friend: Friend
  var now: Date
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var hovering = false
  private var selected: Bool { model.keyboardNav && model.selected == friend.handle }
  private var presence: Presence { friend.presence }
  private var who: String { Format.firstName(friend.displayName) }

  // Where their turn is, worth a line of its own: not idle, and not just sessions sitting open.
  private var turn: (activity: Activity, text: String)? {
    guard presence.status == "online", Format.openCount(presence) == nil, let activity = presence.activity,
      activity.state != "open", let text = Format.turn(activity, who: who)
    else { return nil }
    return (activity, text)
  }

  var body: some View {
    Button {
      model.openProfile(friend.handle)
    } label: {
      HStack(alignment: .top, spacing: 9) {
        AvatarWithDot(handle: friend.handle, name: friend.displayName, status: presence.status, size: 28)
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(friend.displayName).font(theme.bodyBold).lineLimit(2)
            Spacer(minLength: 4)
            if let tokens = presence.tokens {
              Text(Format.tokens(tokens)).font(theme.mono).foregroundStyle(theme.secondary)
            }
          }
          if let turn {
            headline(turn.activity, turn.text)
            let tools = Format.toolLine(presence)
            if !tools.isEmpty {
              Text(tools).font(theme.caption).foregroundStyle(theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
          } else {
            Text(Format.whatText(presence, who: who)).font(theme.small).foregroundStyle(theme.secondary)
              .tint(theme.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          if let song = presence.listening, presence.status != "offline" {
            Text(Format.listening(song)).font(theme.caption).foregroundStyle(theme.secondary)
              .tint(theme.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          if let stats = presence.stats, let daily = stats.daily, !daily.isEmpty {
            // Beside the bars when it fits on one line, under them when it doesn't, so a
            // verdict never breaks in the middle ("a / usual day").
            let words = metrics(stats, daily).font(theme.caption).foregroundStyle(theme.tertiary)
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .lastTextBaseline, spacing: 7) {
                Sparkline(daily: daily)
                words.fixedSize()
              }
              VStack(alignment: .leading, spacing: 3) {
                Sparkline(daily: daily)
                words.fixedSize(horizontal: false, vertical: true)
              }
            }
            .padding(.top, 2)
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
    .accessibilityLabel(label)
    .modifier(RepoLinkAction(presence: presence))
    .modifier(SongLinkAction(presence: presence))
  }

  // "editing · maya/tidepool                47m", wrapping rather than cutting off.
  private func headline(_ activity: Activity, _ text: String) -> some View {
    var line = Text(text).font(theme.font(11.5, bold: true)).foregroundStyle(theme.turnColor(activity.state))
    if let project = Format.project(activity) {
      let dot = Text(verbatim: " · ").foregroundStyle(theme.tertiary)
      let name = ProjectText.text(project, named: activity.project?.name != nil).foregroundStyle(theme.secondary)
      line = Text("\(line)\(dot)\(name)")
    }
    return HStack(alignment: .firstTextBaseline, spacing: 0) {
      line.font(theme.small).tint(theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 6)
      if let time = Format.stateTime(activity, now: now) {
        Text(time).font(theme.font(10.5)).monospacedDigit().foregroundStyle(theme.tertiary)
          .fixedSize()
      }
    }
  }

  // "1.2M today · a usual day", one text so it wraps between words, never inside "today".
  private func metrics(_ stats: Stats, _ daily: [Double]) -> Text {
    var text = Text(verbatim: "")
    if let today = stats.today {
      text = Text(String(localized: "\(Format.tokens(today)) today")).font(theme.mono).foregroundStyle(theme.secondary)
    }
    if let usual = Format.usual(daily) {
      let dot = Text(verbatim: stats.today == nil ? "" : " · ")
      text = Text("\(text)\(dot)\(Text(usual))")
    }
    return text
  }

  private var label: String {
    var parts = [friend.displayName, Format.what(presence, who: who)]
    if let today = presence.stats?.today { parts.append(String(localized: "\(Format.tokens(today)) today")) }
    if let usual = presence.stats?.daily.flatMap(Format.usual) { parts.append(usual) }
    return parts.joined(separator: ", ")
  }
}

// A private project's name has a small lock before it, so it never reads as a public repo.
enum ProjectText {
  static func text(_ project: AttributedString, named: Bool) -> Text {
    guard named else { return Text(project) }
    let lock = Text(Image(systemName: "lock.fill")).font(.system(size: 8))
    return Text("\(lock) \(Text(project))")
  }
}

// A profile picture with the presence dot on its corner, ringed in the panel's colour.
struct AvatarWithDot: View {
  var handle: String
  var name: String
  var status: String
  var size: CGFloat
  @Environment(\.theme) private var theme

  var body: some View {
    Avatar(handle: handle, name: name, size: size)
      .overlay(alignment: .bottomTrailing) {
        PresenceDot(status: status, size: size * 0.27)
          .padding(size * 0.06)
          .background(Circle().fill(theme.background))
          .offset(x: size * 0.06, y: size * 0.06)
      }
  }
}

// Tokens on each of the last 14 days as tiny bars, today in the accent colour; a day without
// any is a flat line, so a gap reads as a day off rather than missing data.
struct Sparkline: View {
  var daily: [Double]
  var height: CGFloat = 16
  @Environment(\.theme) private var theme

  var body: some View {
    let peak = max(daily.max() ?? 0, 1)
    HStack(alignment: .bottom, spacing: 1.5) {
      ForEach(Array(daily.enumerated()), id: \.offset) { day, tokens in
        let today = day == daily.count - 1
        RoundedRectangle(cornerRadius: 1)
          .fill(tokens > 0 ? theme.accent.opacity(today ? 1 : 0.45) : theme.tertiary.opacity(0.5))
          .frame(width: 3, height: tokens > 0 ? max(2.5, height * tokens / peak) : 1.5)
      }
    }
    .frame(height: height, alignment: .bottom)
    .accessibilityHidden(true)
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
        Text(friend.displayName).lineLimit(2)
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
    .buttonStyle(.hoverFill)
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
