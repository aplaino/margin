#if DEBUG
  import SwiftUI

  // Xcode previews: friends in every state, on the Friends tab and their profiles. Open
  // apps/mac/Package.swift in Xcode, then this file, and the canvas shows them (⌥⌘↩). Don't
  // press Run: that launches a second Margin. The model here never connects to margind.
  @MainActor
  enum PreviewData {
    static func model() -> AppModel {
      let model = AppModel()
      model.friends = friends
      let group = GroupInfo(
        id: "6f1c2d3e-0000-4000-8000-000000000001", name: "Weekend hack",
        members: ["me", "maya-chen", "leo-park", "sam-q"], active: true, unread: 2)
      model.groups = [group]
      let now = Date.now.timeIntervalSince1970 * 1000
      let chat: [ChatMessage] = [
        ChatMessage(
          id: "e1", peer: group.peer, direction: "in", text: "", sentAt: now - 3_600_000, kind: "event",
          event: GroupEvent(t: "created", by: "maya-chen")),
        ChatMessage(
          id: "m1", peer: group.peer, direction: "in", text: "who’s around saturday?", sentAt: now - 600_000, from: "maya-chen",
          reactions: [Reaction(by: "sam-q", emoji: "👍"), Reaction(by: "leo-park", emoji: "👍"), Reaction(by: "me", emoji: "🔥")]),
        ChatMessage(id: "m2", peer: group.peer, direction: "in", text: "me, after lunch", sentAt: now - 540_000, from: "sam-q"),
        ChatMessage(id: "m3", peer: group.peer, direction: "in", text: "same", sentAt: now - 530_000, from: "sam-q"),
        ChatMessage(
          id: "m4", peer: group.peer, direction: "out", text: "I’ll bring the board", sentAt: now - 60_000, state: "delivered",
          readBy: ["maya-chen", "sam-q"], reactions: [Reaction(by: "maya-chen", emoji: "❤️")]),
      ]
      model.conversations[group.peer] = chat
      model.latest[group.peer] = chat.last
      model.daemonUp = true
      return model
    }

    static func light() -> Theme { ThemeStyle.graphite.theme(dark: false, accent: Accent.blue.color) }
    static func dark() -> Theme { ThemeStyle.graphite.theme(dark: true, accent: Accent.blue.color) }

    private static let started = Date.now.timeIntervalSince1970 * 1000 - 47 * 60_000
    private static let minutesAgo = { (m: Double) in Date.now.timeIntervalSince1970 * 1000 - m * 60_000 }
    private static let stats = Stats(
      today: 1_200_000, week: 8_400_000, daily: [0, 2e6, 1e6, 3e6, 0, 5e5, 1.2e6, 9e5, 0, 4e6, 2e6, 1e6, 7e5, 1.2e6],
      minutes: 840, days: 9, promptsToday: 42, promptsWeek: 310, prompts: 4_200, sessions: 21, longest: 190,
      tool: "claude-code", model: "claude-opus-5-5")

    private static func online(
      _ handle: String, _ name: String, tokens: Double, status: String = "online", _ activity: Activity,
      others: [Activity]? = nil, listening: Listening? = nil
    ) -> Friend {
      Friend(
        handle: handle, name: name,
        presence: Presence(
          status: status, activity: activity, others: others, listening: listening, tokens: tokens, stats: stats, at: 0),
        lastSeenAt: 0, unread: 0)
    }

    private static func repo(_ name: String) -> Project { Project(visibility: "public", repo: name) }
    private static let secret = Project(visibility: "private")
    private static func named(_ name: String) -> Project { Project(visibility: "private", name: name) }

    static let friends: [Friend] = [
      online(
        "maya-chen", "Maya Chen", tokens: 48_100_000,
        Activity(
          tool: "claude-code", model: "claude-opus-5-5", project: repo("maya-chen/tidepool-ui"), since: started,
          state: "working", work: "edit", agents: 2),
        others: [
          Activity(tool: "codex", project: named("Client app"), since: started, state: "waiting", stateAt: minutesAgo(2)),
          Activity(tool: "claude-code", project: repo("maya-chen/notes"), since: started, state: "working", work: "run"),
        ],
        listening: Listening(title: "Midnight City", artist: "M83", app: "spotify", spotify: "6GyFP1nfCDB8lbD2bG0Hq9")),
      online(
        "leo-park", "Leo Park", tokens: 21_700_000,
        Activity(
          tool: "codex", model: "gpt-6.1-sol", project: named("School"), since: started, state: "approval",
          stateAt: minutesAgo(1), work: "run")),
      online(
        "kai-tanaka", "Kai Tanaka", tokens: 9_300_000,
        Activity(
          tool: "claude-code", model: "claude-fable-5-1", project: repo("kai-tanaka/notes"), since: started,
          state: "waiting", stateAt: minutesAgo(3)),
        listening: Listening(title: "A Very Long Song Title That Keeps Going (Extended Remix)", artist: "Some Artist", app: "music")),
      online(
        "ines-duarte", "Inês Duarte", tokens: 15_000_000,
        Activity(
          tool: "claude-code", model: "claude-sonnet-5-5", project: repo("ines/very-long-repository-name-that-wraps"),
          since: started, state: "working", work: "browser")),
      online(
        "ravi-iyer", "Ravi Iyer", tokens: 4_000_000,
        Activity(tool: "claude-code", project: secret, since: started, state: "working", work: "web", agents: 12)),
      online(
        "nina-kowalski", "Nina Kowalski", tokens: 33_600_000,
        Activity(tool: "opencode", model: "anthropic/claude-sonnet-5-5", project: repo("nkowalski/quill"), since: started)),
      online("omar-haddad", "Omar Haddad", tokens: 2_400_000, Activity(tool: "shell", project: secret, since: started)),
      online(
        "ana-ruiz", "Ana Ruiz", tokens: 112_000_000,
        Activity(tool: "claude-code", project: secret, since: started, state: "open"),
        others: [
          Activity(tool: "claude-code", project: secret, since: started, state: "open"),
          Activity(tool: "claude-code", project: named("School"), since: started, state: "open"),
          Activity(tool: "codex", project: secret, since: started, state: "open"),
        ]),
      online(
        "sam-rivera", "Sam Rivera", tokens: 12_900_000, status: "idle",
        Activity(tool: "claude-code", project: repo("samr/glyphs"), since: started, state: "working", work: "read")),
      Friend(
        handle: "jules-martin", name: "Jules Martin",
        presence: Presence(status: "offline", tokens: 6_800_000, at: 0),
        lastSeenAt: Date.now.timeIntervalSince1970 * 1000 - 4 * 3_600_000, unread: 0),
    ]
  }

  private struct Drawer<Content: View>: View {
    var dark: Bool
    @ViewBuilder var content: Content
    var body: some View {
      let theme = dark ? PreviewData.dark() : PreviewData.light()
      content
        .frame(width: 320, height: 760)
        .background(theme.surface)
        .environment(\.theme, theme)
        .environment(PreviewData.model())
        .preferredColorScheme(dark ? .dark : .light)
    }
  }

  #Preview("Friends · dark") { Drawer(dark: true) { FriendsView() } }
  #Preview("Friends · light") { Drawer(dark: false) { FriendsView() } }
  #Preview("Profile · working") { Drawer(dark: true) { ProfileView(handle: "maya-chen") } }
  #Preview("Group chat") { Drawer(dark: true) { ChatView(handle: "g:6f1c2d3e-0000-4000-8000-000000000001") } }
  #Preview("Chats with a group") { Drawer(dark: false) { ChatsView() } }
  #Preview("Profile · needs approval") { Drawer(dark: false) { ProfileView(handle: "leo-park") } }

  // The tab beside the strip for a new message, at its real size.
  private struct MessageTab: View {
    var dark: Bool
    var preview: String?
    var body: some View {
      let theme = dark ? PreviewData.dark() : PreviewData.light()
      let model = PreviewData.model()
      model.peek = Peek(id: "m1", handle: "maya-chen", name: "Maya Chen", preview: preview)
      return PeekView(onOpen: {})
        .frame(width: 300, height: 48)
        .padding(20)
        .environment(\.theme, theme)
        .environment(model)
        .preferredColorScheme(dark ? .dark : .light)
    }
  }

  #Preview("Message tab · dark") { MessageTab(dark: true, preview: "want to pair on the sync bug after lunch?") }
  #Preview("Message tab · light") { MessageTab(dark: false, preview: "want to pair on the sync bug after lunch?") }
  #Preview("Message tab · name only") { MessageTab(dark: true, preview: nil) }

  // One button of each hover kind; hover them in the canvas's live mode.
  private struct HoverKinds: View {
    var dark: Bool
    var body: some View {
      let theme = dark ? PreviewData.dark() : PreviewData.light()
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 10) {
          Button {} label: {
            Image(systemName: "square.and.pencil").font(theme.font(14)).foregroundStyle(theme.secondary)
              .frame(width: 26, height: 26).contentShape(Rectangle())
          }
          .buttonStyle(.hoverFill)
          Button("Skip") {}.buttonStyle(.hoverFill(bleed: 6)).foregroundStyle(theme.secondary)
          Button {} label: {
            Text("Message").font(theme.font(12, bold: true)).foregroundStyle(theme.onAccent)
              .padding(.horizontal, 14).frame(height: 28)
              .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.accent))
          }
          .buttonStyle(.hoverLift)
          Button("Check for Updates") {}.buttonStyle(.hoverLink)
        }
        NudgeButton(title: "Maya") { _ in }
      }
      .padding(20)
      .background(theme.background)
      .environment(\.theme, theme)
      .environment(PreviewData.model())
      .preferredColorScheme(dark ? .dark : .light)
    }
  }

  #Preview("Button hover · dark") { HoverKinds(dark: true) }
  #Preview("Button hover · light") { HoverKinds(dark: false) }
#endif
