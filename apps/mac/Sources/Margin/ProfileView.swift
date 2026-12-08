import Charts
import SwiftUI

// A friend's profile, or yours as friends see it: who they are, what they're doing now (every
// open session and their song), then their stats: this week's three numbers against the week
// before, tokens on each of the last 14 days against their average, and how they work.
// Everything shown is what they chose to share.
struct ProfileView: View {
  var handle: String
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  private var isMe: Bool { handle == model.me?.handle }
  private var friend: Friend? { model.friend(handle) }
  private var name: String { isMe ? (model.me?.name ?? handle) : (friend?.displayName ?? handle) }
  private var presence: Presence? { isMe ? model.me?.presence : friend?.presence }
  private var stats: Stats? { presence?.stats }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button {
          model.profileOf = nil
        } label: {
          Image(systemName: "chevron.left").font(theme.font(13, bold: true))
            .foregroundStyle(theme.secondary).frame(width: 22, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
        Spacer()
      }
      .padding(.horizontal, 10).padding(.top, 8)

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          header
          if isMe, model.settings?.invisible == true {
            note("You’re invisible: friends see you as offline, with no stats.")
          } else {
            now
            listening
            if let asOf { note(asOf) }
            tiles
            chart
            groups
            if isMe { note("This is what friends see. Hidden stats are switched off in Settings → Privacy.") }
            if !isMe, friend != nil { actions }
          }
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
      }
      .edgeFade(8)

    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      AvatarWithDot(handle: handle, name: name, status: presence?.status ?? "offline", size: 52)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name).font(theme.font(15, bold: true)).fixedSize(horizontal: false, vertical: true)
        Text(verbatim: "@\(handle)").font(theme.caption).foregroundStyle(theme.secondary)
        Text(status).font(theme.small).foregroundStyle(theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 2)
      }
    }
    .padding(.top, 2)
  }

  // Online or idle, or when they were last here.
  private var status: String {
    guard let presence else { return String(localized: "offline") }
    if presence.status == "idle" { return String(localized: "idle") }
    if presence.status != "offline" || isMe { return String(localized: "online") }
    let ago = Format.ago(friend?.lastSeenAt ?? 0)
    return ago.isEmpty ? String(localized: "offline") : String(localized: "offline · last seen \(ago)")
  }

  private var who: String? { isMe ? nil : Format.firstName(name) }

  // MARK: Now

  // Every session they have open, the one friends see first on top in its state's colour.
  @ViewBuilder private var now: some View {
    if let presence, presence.status != "offline", let activity = presence.activity {
      VStack(alignment: .leading, spacing: 5) {
        sectionLabel("Now", "bolt.fill", theme.inTool)
        VStack(alignment: .leading, spacing: 0) {
          session(activity, main: true, last: others.isEmpty)
            .padding(.horizontal, 8)
            .background(
              RoundedRectangle(cornerRadius: theme.nested(16))
                .fill(theme.turnColor(presence.status == "idle" ? nil : activity.state).opacity(0.12)))
          ForEach(Array(others.enumerated()), id: \.offset) { index, other in
            session(other, main: false, last: index == others.count - 1).padding(.horizontal, 8)
          }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: theme.nested(14)).fill(theme.surface))
      }
    }
  }

  // Their song, on its own card, linked to Spotify when it's a Spotify track.
  @ViewBuilder private var listening: some View {
    if let presence, presence.status != "offline", let song = presence.listening {
      VStack(alignment: .leading, spacing: 5) {
        sectionLabel(song.app == "music" ? "Listening on Music" : "Listening on Spotify", "music.note", theme.danger)
        HStack(spacing: 10) {
          icon("music.note", size: 34, tint: theme.danger)
          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: song.title).font(theme.font(12.5, bold: true))
              .fixedSize(horizontal: false, vertical: true)
            if let artist = song.artist {
              Text(verbatim: artist).font(theme.small).foregroundStyle(theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          Spacer(minLength: 0)
          if let url = Format.spotifyURL(song.spotify) {
            Link(destination: url) { Image(systemName: "arrow.up.right") }
              .font(theme.font(11, bold: true)).foregroundStyle(theme.secondary)
              .help("Open in Spotify")
          }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: theme.nested(14)).fill(theme.surface))
        .accessibilityElement(children: .combine)
        .modifier(SongLinkAction(presence: presence))
      }
    }
  }

  // Message, and a nudge (hold it for a very large one), as in a chat.
  private var actions: some View {
    HStack(spacing: 6) {
      Button {
        model.openChat(handle)
      } label: {
        Text("Message").font(theme.font(12, bold: true)).foregroundStyle(theme.onAccent)
          .frame(maxWidth: .infinity).frame(height: 28)
          .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.accent))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      NudgeButton(title: name) { big in model.nudge(handle, big: big) }
        .frame(width: 40, height: 28)
        .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.surface))
    }
    .padding(.top, 2)
  }

  // A section's title with a small coloured symbol, so each part of the profile stands apart.
  private func sectionLabel(_ title: LocalizedStringResource, _ symbol: String, _ color: Color) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol).font(theme.font(9, bold: true)).foregroundStyle(color)
        .accessibilityHidden(true)
      SectionLabel(title)
    }
    .padding(.leading, 2)
  }

  // A session: where its turn is and for how long, its project, its tool and model.
  private func session(_ activity: Activity, main: Bool, last: Bool) -> some View {
    VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 10) {
        icon(activity.tool == "ollama" || activity.tool == "lm-studio" ? "cpu" : "terminal", size: 30)
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline) {
            let idle = main && presence?.status == "idle"
            Text(idle ? String(localized: "idle") : Format.turn(activity, who: who) ?? Format.tool(activity.tool))
              .font(theme.font(12, bold: true))
              .foregroundStyle(idle ? theme.idle : theme.turnColor(activity.state))
            Spacer(minLength: 6)
            if let time = Format.stateTime(activity) {
              Text(time).font(theme.font(10.5)).monospacedDigit().foregroundStyle(theme.tertiary)
            }
          }
          if let project = Format.project(activity) {
            ProjectText.text(project, named: activity.project?.name != nil)
              .font(theme.small).foregroundStyle(theme.secondary).tint(theme.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          let tools = Format.toolLine(Presence(status: "online", activity: activity, at: 0))
          if !tools.isEmpty { Text(tools).font(theme.caption).foregroundStyle(theme.tertiary) }
        }
      }
      .padding(.vertical, 7)
      .modifier(RepoLinkAction(presence: Presence(status: "online", activity: activity, at: 0)))
      if !last { Divider().overlay(theme.divider) }
    }
  }

  private func icon(_ symbol: String, size: CGFloat, tint: Color? = nil) -> some View {
    Image(systemName: symbol).font(theme.font(size * 0.42)).foregroundStyle(tint ?? theme.secondary)
      .frame(width: size, height: size)
      .background(RoundedRectangle(cornerRadius: theme.nested(20)).fill((tint ?? theme.text).opacity(tint == nil ? 0.08 : 0.16)))
      .accessibilityHidden(true)
  }

  private var others: [Activity] {
    guard let presence, presence.status != "offline" else { return [] }
    return presence.others ?? []
  }

  // An offline friend's stats are from when they were last here.
  private var asOf: String? {
    guard !isMe, presence?.status == "offline", stats != nil else { return nil }
    let ago = Format.ago(friend?.lastSeenAt ?? 0)
    return ago.isEmpty ? nil : String(localized: "Stats as of \(ago)")
  }

  // MARK: This week

  private var tiles: some View {
    VStack(alignment: .leading, spacing: 6) {
      sectionLabel("This week", "chart.bar.fill", theme.accent)
      HStack(alignment: .top, spacing: 6) {
        tile(stats?.week.map(Format.tokens), "tokens", shared: share(\.tokens),
             note: stats?.daily.flatMap(Format.weekChange), up: weekUp)
        tile(stats?.promptsWeek.map(Format.tokens), "prompts", shared: share(\.prompts),
             note: stats?.promptsWeek.map { String(localized: "\(Format.tokens(($0 / 7).rounded())) a day") })
        tile(stats?.minutes.map(Format.hours), "in tools", shared: share(\.time),
             note: stats?.minutes.map { String(localized: "\(Format.hours($0 / 7)) a day") })
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  // More tokens this week than the week before.
  private var weekUp: Bool {
    guard let daily = stats?.daily, daily.count == 14 else { return false }
    return daily.suffix(7).reduce(0, +) > daily.prefix(7).reduce(0, +) * 1.05
  }

  private func tile(
    _ value: String?, _ label: LocalizedStringResource, shared: Bool, note: String? = nil, up: Bool = false
  ) -> some View {
    VStack(spacing: 2) {
      Text(verbatim: shared ? (value ?? "–") : String(localized: "Hidden"))
        .font(theme.font(shared && value != nil ? 17 : 12, bold: true)).monospacedDigit()
        .foregroundStyle(shared && value != nil ? theme.text : theme.tertiary)
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(height: 22)
      Text(label).font(theme.caption).foregroundStyle(theme.secondary).lineLimit(1)
      if shared, let note {
        Text(note).font(theme.font(10, bold: up)).foregroundStyle(up ? theme.inTool : theme.tertiary)
          .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
          .padding(.top, 1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.vertical, 9).padding(.horizontal, 3)
    .background(RoundedRectangle(cornerRadius: theme.nested(14)).fill(theme.surface))
    .accessibilityElement(children: .combine)
  }

  // MARK: Last 14 days

  @ViewBuilder private var chart: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        sectionLabel("Last 14 days", "calendar", theme.accent)
        Spacer()
        if let daily = stats?.daily, !daily.isEmpty {
          Text("average \(Format.tokens(Format.average(daily)))").font(theme.font(10.5)).foregroundStyle(theme.tertiary)
        }
      }
      .padding(.trailing, 2)
      if let daily = stats?.daily, !daily.isEmpty {
        let peak = max(daily.max() ?? 0, 1)
        let days = Format.weekdays(count: daily.count)
        VStack(spacing: 4) {
          // Days as categories: a bar's width ratio is a share of its category's slot, and a
          // numeric axis has no slots, so every bar would be drawn zero wide.
          Chart {
            ForEach(Array(daily.enumerated()), id: \.offset) { day, tokens in
              BarMark(x: .value("Day", String(day)), y: .value("Tokens", tokens), width: .ratio(0.7))
                .foregroundStyle(day == daily.count - 1 ? theme.accent : theme.accent.opacity(0.45))
                .cornerRadius(2)
            }
            RuleMark(y: .value("Average", Format.average(daily)))
              .foregroundStyle(theme.tertiary.opacity(0.7))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          }
          .chartXAxis(.hidden).chartYAxis(.hidden)
          .chartYScale(domain: 0...peak)
          .frame(height: 64)
          HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
              Text(verbatim: day).frame(maxWidth: .infinity)
                .foregroundStyle(index == days.count - 1 ? theme.text : theme.tertiary)
                .fontWeight(index == days.count - 1 ? .semibold : .regular)
            }
          }
          .font(theme.font(9.5))
        }
        .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: theme.nested(14)).fill(theme.surface))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tokens on each of the last 14 days")
        .accessibilityValue(summary(daily))
      } else {
        Text(share(\.tokens) ? "Nothing yet" : "Hidden").font(theme.caption).foregroundStyle(theme.tertiary)
      }
      let line = [
        stats?.days.map { String(localized: "Active \($0) of the last 14 days") },
        stats?.today.map { String(localized: "\(Format.tokens($0)) today") },
        stats?.daily.flatMap(Format.usual),
      ].compactMap { $0 }
      if !line.isEmpty {
        Text(verbatim: line.joined(separator: " · ")).font(theme.caption).foregroundStyle(theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.leading, 2)
      }
    }
  }

  private func summary(_ daily: [Double]) -> String {
    let today = Format.tokens(daily.last ?? 0)
    let average = Format.tokens(Format.average(daily))
    return String(localized: "\(today) today, average \(average) a day")
  }

  // MARK: How they work

  private var workTitle: LocalizedStringResource {
    if isMe { return "How you work" }
    return "How they work"
  }

  @ViewBuilder private var groups: some View {
    SettingsGroup(workTitle) {
      row("Mostly in", stats?.tool.map(Format.tool), shared: share(\.tool))
      row("Model", stats?.model, shared: share(\.model))
      row("Sessions this week", stats?.sessions.map { "\($0)" }, shared: share(\.time))
      row("Longest session", stats?.longest.map(Format.hoursMinutes), shared: share(\.time))
      row("Prompts today", stats?.promptsToday.map(Format.tokens), shared: share(\.prompts))
      row("Prompts, all time", stats?.prompts.map(Format.tokens), shared: share(\.prompts))
      row("Tokens, all time", presence?.tokens.map(Format.tokens), shared: share(\.tokens), last: true)
    }
  }

  private func row(_ label: LocalizedStringResource, _ value: String?, shared: Bool, last: Bool = false) -> some View {
    SettingsRow(label: label, last: last) {
      Text(verbatim: shared ? (value ?? "–") : String(localized: "Hidden"))
        .font(theme.mono).monospacedDigit()
        .foregroundStyle(shared && value != nil ? theme.text : theme.tertiary)
        .lineLimit(2)
    }
    .font(theme.small)
  }

  // On your own profile a switched-off stat says Hidden; a friend's is just missing.
  private func share(_ key: KeyPath<Share, Bool>) -> Bool {
    guard isMe, let share = model.settings?.share else { return true }
    return share[keyPath: key]
  }

  private func share(_ key: KeyPath<Share, Bool?>) -> Bool {
    guard isMe, let share = model.settings?.share else { return true }
    return share[keyPath: key] ?? true
  }

  private func note(_ text: String) -> some View {
    Text(verbatim: text).font(theme.caption).foregroundStyle(theme.tertiary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func note(_ text: LocalizedStringResource) -> some View {
    Text(text).font(theme.caption).foregroundStyle(theme.tertiary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

// A GitHub profile picture, with initials in the accent colour until it arrives (or if it can't).
struct Avatar: View {
  var handle: String
  var name: String
  var size: CGFloat
  // Behind the initials until the picture loads; the accent colour unless given.
  var color: Color? = nil
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  private var initials: String {
    let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
    return String(words.prefix(2).compactMap(\.first)).uppercased()
  }

  var body: some View {
    ZStack {
      Circle().fill(color ?? theme.accent)
      Text(verbatim: initials).font(theme.font(size * 0.36, bold: true)).foregroundStyle(color == nil ? theme.onAccent : .white)
      if let image = model.avatars[handle] {
        Image(nsImage: image).resizable().scaledToFill()
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .overlay(Circle().strokeBorder(theme.border, lineWidth: 0.5))
    .onAppear { model.loadAvatar(handle) }
    .accessibilityHidden(true)
  }
}
