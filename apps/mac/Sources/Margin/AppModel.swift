import AppKit
import Foundation
import Observation

enum Tab { case friends, chats, global, add, settings }
enum SetupStep { case welcome, guide, signIn, tools, addFriend, done }

@Observable @MainActor
final class AppModel {
  let prefs = Prefs()
  let client = DaemonClient(path: DaemonClient.defaultPath())
  let updates = Updates()
  @ObservationIgnored let notifier = Notifier()
  var notificationAccess = NotificationAccess.unknown
  // Called when the connection to margind drops, so a new one can be started.
  var onDaemonLost: (() -> Void)?
  // Opens the drawer on a chat, as clicking the tab beside the strip does.
  @ObservationIgnored var onOpenChat: ((String) -> Void)?
  // Replies from notifications wait here while margind isn't connected yet.
  @ObservationIgnored private var pendingReplies: [(handle: String, text: String)] = []
  // The friend the last reply from a notification went to, until margind answers.
  @ObservationIgnored private var replyingTo: String?

  var daemonUp = false
  var me: SelfInfo?
  var settings: PrivacySettings?
  var tools: [ToolState] = []
  var friends: [Friend] = []
  var groups: [GroupInfo] = []
  var requests = Requests(incoming: [], outgoing: [])
  var conversations: [String: [ChatMessage]] = [:]
  // The newest message with each friend, for the Chats tab.
  var latest: [String: ChatMessage] = [:]
  var loginCode: (code: String, uri: String)?
  var loginError: String?
  var signingIn = false
  // Last result per operation, for showing errors and notes where they happened.
  var results: [String: (ok: Bool, message: String?)] = [:]
  // Why the last nudge didn't go, in the chat it was sent from, for a few seconds.
  var nudgeRefused: (handle: String, message: String)?
  // Who each nudge still waiting for margind's answer was for, oldest first.
  @ObservationIgnored private var nudging: [String] = []
  @ObservationIgnored private var nudgeRefusedTimer: Task<Void, Never>?
  // Bumped on each new incoming message; the strip pulses once.
  var pulse = 0
  // Bumped when a friend's nudge should shake Margin; `bigShake` for a very large one.
  var shake = 0
  @ObservationIgnored var bigShake = false
  // When each group's nudges last shook Margin.
  @ObservationIgnored private var lastShake: [String: Date] = [:]
  // The message tab beside the strip, while it's out.
  var peek: Peek?
  @ObservationIgnored private var lastAlert: [String: Date] = [:]
  // Friends coming online: the rules, and who's gathered for the next note.
  @ObservationIgnored private var arrivals = Arrivals()
  @ObservationIgnored private var arriving: [String] = []
  var moveError: String?
  // The how-it-works pages, opened again from Settings.
  var showGuide = false { didSet { readOpenChat() } }
  // What's New, shown the next time the drawer opens after an update with a new edition.
  var showWhatsNew = false { didSet { readOpenChat() } }
  // What it shows: the highlights while their edition is new, and the releases since you last looked.
  var whatsNewHighlights = false
  var whatsNewReleases: [WhatsNew.Release] = []

  // What's New with everything in it, from Settings.
  func showAllWhatsNew() {
    whatsNewHighlights = true
    whatsNewReleases = WhatsNew.releases
    showWhatsNew = true
  }

  func whatsNewSeen() {
    showWhatsNew = false
    prefs.whatsNewSeen = WhatsNew.edition
    prefs.lastBuildSeen = WhatsNew.currentBuild
  }
  // The version of an update downloaded while the drawer was open, waiting for Update Now; and
  // one found and still downloading.
  var updateReady: String?
  var updateFound: String?
  // Crash and error reports waiting on this Mac, and when the oldest was kept.
  var reports: (count: Int, crash: Bool, since: Date?) = (0, false, nil)
  // Errors (not crashes) waited long enough to ask about in the drawer, and what they'd send
  // once you ask to see it.
  var askAboutErrors = false
  var waitingReports: [WaitingReport]?
  // Find friends, the people you've blocked, and safety numbers shown so far.
  var directory: [Person] = []
  var blocked: [String] = []
  var safety: [String: String] = [:]
  var showThemeEditor = false { didSet { readOpenChat() } }
  // The Settings page open, or the list of them.
  var settingsPage: SettingsPage? { didSet { cursor = nil } }
  private var askingAboutReports = false

  var expanded = false {
    didSet {
      settled = false
      guard expanded else { return }
      checkWaitingErrors()
      // Opened on purpose, it's read at once; opened by the pointer passing over the strip, only
      // once it has stayed open a moment, so brushing the edge doesn't read anything.
      if openedByHover {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
          guard let self, self.expanded, !self.settled else { return }
          self.settled = true
          self.readOpenChat()
        }
      } else {
        settled = true
        readOpenChat()
      }
    }
  }
  // Set by the drawer just before it opens.
  var openedByHover = false
  private var settled = false

  // The chat you can actually see: the drawer open (and, if hover opened it, open for a moment)
  // on it, with nothing in front (setup, the guide, What's New, the theme editor, an error).
  // Only then does a message there count as read, and only then is its alert held back.
  var chatOnScreen: String? {
    let covered =
      !daemonUp || needsSetup || showGuide || showWhatsNew || showThemeEditor || me?.connection == "update-required"
    return Self.chatOnScreen(chatWith, expanded: expanded, settled: settled, covered: covered)
  }

  static func chatOnScreen(_ chat: String?, expanded: Bool, settled: Bool, covered: Bool) -> String? {
    expanded && settled && !covered ? chat : nil
  }
  var stripHovered = false
  // Where the drawer is showing right now: under the menu bar item, or at a screen edge
  // (including when macOS has hidden the menu bar item).
  var atTop = false
  var menuBarHidden = false
  var tab: Tab = .friends
  var chatWith: String?
  // Search on the Chats tab: what's typed (kept while a chat opened from it is open, as in
  // Messages), the messages found and the search they answer.
  var chatSearch = ""
  var searchResults: [ChatMessage] = []
  var searchedFor: String?
  // Asks the Chats tab to put the keyboard in its search field (⌘F).
  var wantsSearchFocus = false
  // New chat on the Chats tab: a friend picker, and what it's filtered by.
  var newChat = false
  var newChatFilter = ""
  // New Group: the friends picked so far and an optional name.
  var newGroup = false
  var groupPicks: [String] = []
  var groupName = ""
  // A message to scroll to and outline briefly once its chat has it (a search result).
  var jumpTo: String?
  // The profile open (a friend's, or yours); a chat opened from it comes back to it.
  var profileOf: String?
  // GitHub profile pictures, fetched once each (URLCache keeps them across launches).
  var avatars: [String: NSImage] = [:]
  @ObservationIgnored private var avatarLoads: Set<String> = []
  // The friend picked with ↑/↓, highlighted in the list.
  var selected: String?
  // True while you're moving around with the keyboard: outlines show only then, like focus
  // rings. Clicking, scrolling or moving the pointer over the drawer turns it off.
  var keyboardNav = false
  // The control (Add, Settings) or message (chat) outlined with ↑/↓.
  var cursor: String?
  // What ↑/↓ can reach on the Add or Settings tab, as the views last reported it.
  @ObservationIgnored var controls: [Control] = []
  // True while the drawer has the keyboard (opened with ⌥M, or clicked into); only then may a
  // field take focus by itself, so keystrokes meant for your work never land in Margin.
  var drawerFocused = false
  var setupStep: SetupStep = .welcome
  // Times are shown in the Mac's time zone, which macOS changes as you travel (Date & Time →
  // Set time zone automatically). A running app keeps the old one until it's told to look again.
  var timeZone = TimeZone.current

  // A release build running from Downloads runs from a temporary read-only copy
  // (App Translocation): it can't update itself, and tool hooks would point at a path
  // that disappears.
  var misplaced: Bool {
    let path = Bundle.main.bundlePath
    return updates.enabled && (path.contains("/AppTranslocation/") || !path.hasPrefix("/Applications/"))
  }

  var signedIn: Bool { daemonUp && me != nil && me?.connection != "signed-out" }
  var needsSetup: Bool { daemonUp && (!signedIn || !prefs.setupDone) }
  var unreadTotal: Int { friends.reduce(0) { $0 + $1.unread } + groups.reduce(0) { $0 + $1.unread } }

  // Friends and groups you've talked in, most recent conversation first.
  var chats: [String] {
    let peers = friends.map(\.handle) + groups.map(\.peer)
    return peers.filter { latest[$0] != nil }.sorted { latest[$0]!.sentAt > latest[$1]!.sentAt }
  }

  func group(_ peer: String) -> GroupInfo? {
    guard peer.hasPrefix("g:") else { return nil }
    return groups.first { $0.peer == peer }
  }

  func unread(_ peer: String) -> Int { group(peer)?.unread ?? friend(peer)?.unread ?? 0 }

  // A friend's name, or the handle of a group member who isn't a friend.
  func name(_ handle: String) -> String {
    handle == me?.handle ? String(localized: "You") : friend(handle)?.displayName ?? handle
  }

  // Its name, or who else is in it: "Maya, Leo and Kai".
  func title(_ group: GroupInfo) -> String {
    if let name = group.name { return name }
    let others = group.members.filter { $0 != me?.handle }.map { friend($0)?.displayName ?? $0 }
    return others.isEmpty ? String(localized: "Group") : ListFormatter.localizedString(byJoining: others)
  }

  // A chat's title: a friend's name or a group's.
  func chatTitle(_ peer: String) -> String {
    if peer.hasPrefix("g:") { return group(peer).map(title) ?? String(localized: "Group") }
    return friend(peer)?.displayName ?? peer
  }

  // What's sent to margind, which takes up to 100 characters.
  var searchQuery: String { String(chatSearch.trimmingCharacters(in: .whitespaces).prefix(100)) }
  var searching: Bool { !searchQuery.isEmpty }

  // Friends whose name or handle has the search in it, by name.
  var searchFriends: [Friend] {
    let query = searchQuery
    return byName(friends.filter {
      $0.displayName.localizedCaseInsensitiveContains(query) || $0.handle.localizedCaseInsensitiveContains(query)
    })
  }

  // Everyone you could message, by name, narrowed by the New chat filter.
  var newChatFriends: [Friend] {
    let filter = newChatFilter.trimmingCharacters(in: .whitespaces)
    return byName(friends.filter {
      filter.isEmpty || $0.displayName.localizedCaseInsensitiveContains(filter)
        || $0.handle.localizedCaseInsensitiveContains(filter)
    })
  }

  private func byName(_ list: [Friend]) -> [Friend] {
    list.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
  }

  // What ↑/↓ moves through on the Chats tab: the New chat picker, search results (friends, then
  // messages as "m:" and their id), or the chats.
  var chatsList: [String] {
    if newChat { return newChatFriends.map(\.handle) }
    if searching { return searchFriends.map(\.handle) + searchResults.map { "m:\($0.id)" } }
    return chats
  }

  // In a tool first, then online, then idle; offline listed apart.
  // The friends with a dot in the menu bar or on the strip, at most `limit`. When unread rings
  // the sender's dot, whoever wrote comes first, so their ring is never past the "+N".
  func dotFriends(limit: Int) -> [Friend] {
    let online = onlineFriends
    let ordered = prefs.unreadDots == "count" ? online : online.filter { $0.unread > 0 } + online.filter { $0.unread == 0 }
    return Array(ordered.prefix(limit))
  }

  // Whether a dot carries the unread ring.
  func ringed(_ friend: Friend) -> Bool { prefs.unreadDots != "count" && friend.unread > 0 }

  // The unread count shows unless rings alone are chosen and every unread message is from
  // someone with a ringed dot; anything else (a group, someone offline or past the limit) still
  // shows the count, so nothing unread is ever invisible.
  func showsUnreadCount(shown: [Friend]) -> Bool {
    guard unreadTotal > 0 else { return false }
    guard prefs.unreadDots == "ring" else { return true }
    return shown.filter { $0.unread > 0 }.reduce(0) { $0 + $1.unread } < unreadTotal
  }

  var onlineFriends: [Friend] {
    func rank(_ f: Friend) -> Int {
      if f.presence.status == "idle" { return 2 }
      return f.presence.activity == nil ? 1 : 0
    }
    return friends.filter(\.isOnline).sorted {
      (rank($0), $0.displayName.lowercased()) < (rank($1), $1.displayName.lowercased())
    }
  }
  var offlineFriends: [Friend] {
    friends.filter { !$0.isOnline }.sorted { $0.lastSeenAt > $1.lastSeenAt }
  }

  init() {
    updates.model = self
    // Friends right after setup, to find people; Chats on every launch after, for talking.
    if prefs.setupDone { tab = .chats }
    client.onConnected = { [weak self] up in
      guard let self else { return }
      daemonUp = up
      if up {
        sendListening(nowPlaying.current)
        let waiting = pendingReplies
        pendingReplies = []
        for reply in waiting { self.reply(reply.text, to: reply.handle) }
      } else {
        me = nil
        nudging = []
        onDaemonLost?()
      }
    }
    client.onPush = { [weak self] push in self?.handle(push) }
    NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) {
      [weak self] _ in
      MainActor.assumeIsolated {
        NSTimeZone.resetSystemTimeZone()
        self?.timeZone = .current
      }
    }
    arrivals.settle(from: .now)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
      [weak self] _ in MainActor.assumeIsolated { self?.arrivals.settle(from: .now) }
    }
  }

  // Connects to margind and starts notifications. Separate from init, so a model made for
  // Xcode previews never touches a running Margin.
  func start() {
    // After an update with something new, What's New opens with the drawer; a fresh install
    // learns the same from setup, so it never sees this edition.
    let current = WhatsNew.currentBuild
    if !prefs.setupDone {
      prefs.whatsNewSeen = WhatsNew.edition
      prefs.lastBuildSeen = current
    } else if current > 0 {
      whatsNewHighlights = prefs.whatsNewSeen != WhatsNew.edition
      whatsNewReleases = WhatsNew.unseen(WhatsNew.releases, lastSeen: prefs.lastBuildSeen, current: current)
      showWhatsNew = whatsNewHighlights || !whatsNewReleases.isEmpty
    }
    client.start()
    notifier.start(self)
    nowPlaying.onChange = { [weak self] in
      self?.playing = $0
      self?.sendListening($0)
    }
    nowPlaying.start()
  }

  @ObservationIgnored private let nowPlaying = NowPlaying()
  // The song on this Mac, for the line at the foot of Friends.
  var playing: Listening?
  // Private projects open now or named, for Settings → Privacy.
  var projects: [LocalProject] = []
  // Global, the public room: its last 500 messages, and when you last sent one (slow mode).
  var globalMessages: [GlobalMessage] = []
  var globalSentAt: Date?

  func sendGlobal(_ text: String) {
    globalSentAt = .now
    request("global.send", ["text": text])
  }

  // One reaction each: the same emoji again takes yours back, another replaces it. Shown
  // straight away; the server sends it to everyone else.
  func reactGlobal(_ message: GlobalMessage, _ emoji: String) {
    guard let handle = me?.handle else { return }
    let next = message.reactions?.first { $0.by == handle }?.emoji == emoji ? nil : emoji
    setGlobalReaction(message.id, by: handle, emoji: next)
    request("global.react", ["id": message.id, "emoji": next ?? NSNull()])
  }

  private func setGlobalReaction(_ id: String, by: String, emoji: String?) {
    guard let index = globalMessages.firstIndex(where: { $0.id == id }) else { return }
    var list = (globalMessages[index].reactions ?? []).filter { $0.by != by }
    if let emoji { list.append(Reaction(by: by, emoji: emoji)) }
    globalMessages[index].reactions = list.isEmpty ? nil : list
  }

  private func receiveGlobal(_ message: GlobalMessage) {
    guard !globalMessages.contains(where: { $0.id == message.id }) else { return }
    globalMessages.append(message)
    if globalMessages.count > 500 { globalMessages.removeFirst(globalMessages.count - 500) }
  }

  // The song friends see now, after your settings: none while invisible or switched off.
  var sharedSong: Listening? {
    guard let song = playing, let settings, !settings.invisible, settings.share.listening ?? true else { return nil }
    switch song.app {
    case "spotify": return settings.share.spotify ?? true ? song : nil
    case "music": return settings.share.music ?? true ? song : nil
    default: return (settings.share.spotify ?? true) && (settings.share.music ?? true) ? song : nil
    }
  }

  // margind keeps only what it was last told, so it's told again whenever it (re)connects.
  private func sendListening(_ listening: Listening?) {
    guard let listening else { return request("listening") }
    var song: [String: Any] = ["title": listening.title]
    song["artist"] = listening.artist
    song["app"] = listening.app
    song["spotify"] = listening.spotify
    request("listening", ["listening": song])
  }

  func request(_ op: String, _ fields: [String: Any] = [:]) {
    results[op] = nil
    var body = fields
    body["op"] = op
    client.send(body)
  }

  func friend(_ handle: String) -> Friend? { friends.first { $0.handle == handle } }

  private func handle(_ push: Push) {
    switch push {
    case .selfInfo(let info):
      // Too old for the server: look for an update straight away.
      if info.connection == "update-required", me?.connection != "update-required" { updates.checkInBackground() }
      // Back online: everyone's presence arrives again, and none of it is anyone arriving.
      if info.connection == "online", me?.connection != "online" { arrivals.settle(from: .now) }
      me = info
      if info.connection == "signed-out" { setupStep = prefs.setupDone ? .signIn : setupStep }
    case .loginCode(let code, let uri):
      loginCode = (code, uri)
      // Only ever open GitHub's own page.
      if let url = URL(string: uri), url.scheme == "https", url.host == "github.com" {
        NSWorkspace.shared.open(url)
      }
    case .loginDone:
      signingIn = false
      loginCode = nil
      loginError = nil
      if !prefs.setupDone { setupStep = .tools }
    case .loginFailed(let error):
      signingIn = false
      loginCode = nil
      loginError = error
    case .signedInElsewhere:
      signingIn = false
      loginCode = nil
      loginError = String(localized: "You signed in on another Mac.")
    case .settings(let s): settings = s
    case .tools(let t): tools = t
    case .roster(let r):
      let wasOnline = Dictionary(friends.map { ($0.handle, $0.isOnline) }, uniquingKeysWith: { first, _ in first })
      friends = r
      noticeArrivals(wasOnline)
      if let selected, !r.contains(where: { $0.handle == selected }) { self.selected = nil }
      readOpenChat()
    case .requests(let r): requests = r
    case .global(let message): receiveGlobal(message)
    case .globalReaction(let id, let by, let emoji): setGlobalReaction(id, by: by, emoji: emoji)
    case .reacted(let message, let reaction): received(message, reaction: reaction)
    case .message(let message):
      var list = conversations[message.peer] ?? []
      if let index = list.firstIndex(where: { $0.id == message.id }) {
        list[index] = message
        if message.unsent { notifier.remove([message.id]) }
      } else {
        list.append(message)
        if message.incoming && !message.isEvent { received(message) }
      }
      conversations[message.peer] = list.sorted { $0.sentAt < $1.sentAt }
      // Newer than what the Chats tab shows, or a state change to the same message.
      let shown = latest[message.peer]
      if shown == nil || shown?.id == message.id || message.sentAt >= shown?.sentAt ?? 0 {
        latest[message.peer] = message
      }
    case .history(let with, let messages):
      conversations[with] = messages
      if let last = messages.last, last.sentAt >= latest[with]?.sentAt ?? 0 { latest[with] = last }
    case .chats(let list):
      latest = Dictionary(list.map { ($0.peer, $0) }, uniquingKeysWith: { first, _ in first })
    case .groups(let list):
      groups = list
      readOpenChat()
    case .result(let op, let ok, let data, let error):
      results[op] = (ok, ok ? data?.note : error)
      if op == "nudge" { nudgeAnswered(ok: ok, error: error) }
      if op == "send", let to = replyingTo {
        replyingTo = nil
        if !ok { notifier.replyFailed(to: to, name: friend(to)?.displayName ?? to, error: error) }
      }
      if ok, op == "group.create", let id = data?.group {
        newGroup = false
        newChat = false
        openChat("g:\(id)")
      }
      if ok, let people = data?.people { directory = people }
      if ok, let list = data?.blocked { blocked = list }
      if ok, let handle = data?.handle, let number = data?.safety { safety[handle] = number }
      if ok, op == "reports.list" { waitingReports = data?.reports ?? [] }
      if ok, op == "projects" { projects = data?.projects ?? [] }
      if ok, op == "global.history" { globalMessages = Array((data?.global ?? []).suffix(500)) }
      if !ok, op == "global.send" { globalSentAt = nil }
      // A reaction the server turned away: back to what it has.
      if !ok, op == "global.react" { request("global.history") }
      // Only the answer to what's in the field now; an older search can answer late.
      if ok, op == "search", let query = data?.query, query == searchQuery {
        searchResults = data?.messages ?? []
        searchedFor = query
      }
      // A friend you removed or blocked has no chat to stay in.
      if ok, op == "friend.remove" || op == "block" {
        chatWith = nil
        profileOf = nil
      }
    case .reports(let count, let crash, let since):
      reports = (count, crash, since)
      handleReports()
    case .ping(let n):
      // Straight to the socket: going through request() would touch observed state each time.
      let alert = NSApp.modalWindow
      client.send([
        "op": "pong", "n": n, "menuBar": prefs.menuBar, "expanded": expanded,
        "modal": alert != nil, "modalHidden": alert.map { !$0.occlusionState.contains(.visible) } ?? false,
      ])
    case .export(let data):
      results["account.export"] = (true, nil)
      NSApp.activate()
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "margin-export.json"
      panel.allowedContentTypes = [.json]
      if panel.runModal() == .OK, let url = panel.url { try? data.write(to: url) }
    }
  }

  // A new message, or someone's `reaction` to yours.
  private func received(_ message: ChatMessage, reaction: Reaction? = nil) {
    // Whether macOS still allows notifications decides which kind this is.
    if prefs.alerts == "macos" {
      notifier.refresh { [weak self] in self?.alert(message, reaction: reaction) }
    } else {
      alert(message, reaction: reaction)
    }
  }

  // Paused or the chat open: it still counts as unread, it just doesn't call for attention.
  private func alert(_ message: ChatMessage, reaction: Reaction? = nil) {
    let now = Date.now
    let from = reaction?.by ?? message.from
    // In a group: "Maya in Weekend hack".
    let title = group(message.peer).map { String(localized: "\(name(from ?? "")) in \(title($0))") }
    let alert = Alerts.decide(
      message, reaction: reaction?.emoji, from: friend(from ?? message.peer), title: title, mode: prefs.alerts,
      content: prefs.alert,
      allowed: notificationAccess == .allowed, paused: prefs.alertsPaused,
      reading: chatOnScreen == message.peer, expanded: expanded, lastAlert: lastAlert[message.peer], now: now)
    if alert.loud { lastAlert[message.peer] = now }
    // A nudge shakes Margin, even with their chat open.
    if Alerts.shakes(message, setting: prefs.nudges, paused: prefs.alertsPaused, lastShake: lastShake[message.peer], now: now) {
      if message.inGroup { lastShake[message.peer] = now }
      bigShake = message.bigNudge
      shake += 1
    }
    switch alert {
    case .quiet: break
    case .pulse: pulse += 1
    case .peek(let next):
      pulse += 1
      peek = next
    case .update(let next): peek = next
    case .notify(let content): notifier.post(content)
    }
  }

  // The chat field's send: the link preview is fetched here, on the sender's Mac, and follows
  // the message.
  // At most one to each friend every 10 seconds, a very large one every 2 minutes; margind
  // says why when it won't send one.
  func nudge(_ handle: String, big: Bool = false) {
    nudging.append(handle)
    request("nudge", big ? ["to": handle, "big": true] : ["to": handle])
  }

  // The reason shows in that friend's chat only, and goes after a few seconds rather than
  // staying until the next nudge; pressing again while it shows starts the few seconds over.
  private func nudgeAnswered(ok: Bool, error: String?) {
    let handle = nudging.isEmpty ? nil : nudging.removeFirst()
    nudgeRefusedTimer?.cancel()
    guard !ok, let handle else {
      nudgeRefused = nil
      return
    }
    nudgeRefused = (handle, error ?? String(localized: "Couldn’t send"))
    nudgeRefusedTimer = Task { [weak self] in
      try? await Task.sleep(for: .seconds(4))
      guard !Task.isCancelled else { return }
      self?.nudgeRefused = nil
    }
  }

  func send(_ text: String, to handle: String) {
    request("send", ["to": handle, "text": text])
    guard settings?.linkPreviews ?? true, let url = LinkPreviews.firstLink(in: text) else { return }
    Task {
      guard let preview = await LinkPreviews.fetch(url),
        let data = try? JSONEncoder().encode(preview),
        let object = try? JSONSerialization.jsonObject(with: data)
      else { return }
      request("preview", ["to": handle, "preview": object])
    }
  }

  // Reply on a notification: sent like the chat field, and the chat is read, as in Messages.
  // Waits for margind if clicking Reply is what opened Margin.
  func reply(_ text: String, to handle: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    guard daemonUp else {
      pendingReplies.append((handle, text))
      return
    }
    replyingTo = handle
    send(text, to: handle)
    markRead(handle)
  }

  func markRead(_ handle: String) {
    request("read", ["handle": handle])
    notifier.removeThread(handle)
  }

  // Settings → Notifications → Friends coming online: who went offline, and who came online
  // worth a note. The first list from margind is where everyone already was.
  private func noticeArrivals(_ wasOnline: [String: Bool]) {
    guard !wasOnline.isEmpty else { return }
    let now = Date.now
    let start = arriving.isEmpty
    for friend in friends {
      guard let was = wasOnline[friend.handle], was != friend.isOnline else { continue }
      if !friend.isOnline {
        arrivals.left(friend.handle, at: now)
      } else if wantsArrival(friend.handle), arrivals.arrived(friend.handle, at: now) {
        arriving.append(friend.handle)
      }
    }
    guard start, !arriving.isEmpty else { return }
    Task {
      try? await Task.sleep(for: .seconds(Arrivals.batch))
      showArrivals()
    }
  }

  private func wantsArrival(_ handle: String) -> Bool {
    switch prefs.friendsOnline {
    case "everyone": true
    case "close": settings?.closeFriends.contains(handle) ?? false
    default: false
    }
  }

  // One note for everyone gathered who's still online. A message showing wins, and nothing
  // shows while alerts are paused or the drawer is open. It follows Notifications → Show as
  // message tabs do: none on Glow only, and what they're doing only on Preview.
  private func showArrivals() {
    let handles = arriving.filter { friend($0)?.isOnline == true }
    arriving = []
    guard let first = handles.first.flatMap(friend), !prefs.alertsPaused, prefs.alert != "glow", !expanded,
      peek == nil || peek?.online != nil, arrivals.show(handles, at: .now)
    else { return }
    let names = handles.compactMap(friend).map(\.displayName)
    let line =
      switch names.count {
      case 1: String(localized: "\(names[0]) is online")
      case 2: String(localized: "\(names[0]) and \(names[1]) are online")
      default: String(localized: "\(names[0]), \(names[1]) and \(names.count - 2) more are online")
      }
    peek = Peek(
      id: UUID().uuidString, handle: names.count == 1 ? first.handle : "", name: line,
      preview: names.count == 1 && prefs.alert == "preview" ? Alerts.doing(first.presence, who: Format.firstName(first.displayName)) : nil,
      online: first.presence.status)
  }

  // A chat on screen leaves nothing in it unread: when a message arrives in it, and when the
  // drawer opens back onto it after messages came while it was closed (it stays on that chat).
  private func readOpenChat() {
    guard let chat = chatOnScreen, unread(chat) > 0 else { return }
    markRead(chat)
  }

  // ↑/↓ through the list on screen: friends, or chats.
  func moveSelection(_ delta: Int) {
    let handles = tab == .chats ? chatsList : (onlineFriends + offlineFriends).map(\.handle)
    guard !handles.isEmpty else { return }
    // The first press after using the mouse shows where you are rather than moving on.
    if !keyboardNav, let selected, handles.contains(selected) {
      keyboardNav = true
      return
    }
    keyboardNav = true
    let current = selected.flatMap { handles.firstIndex(of: $0) } ?? (delta > 0 ? -1 : handles.count)
    selected = handles[min(max(current + delta, 0), handles.count - 1)]
  }

  func moveCursor(_ delta: Int) {
    let ids = controls.map(\.id)
    guard !ids.isEmpty else { return }
    keyboardNav = true
    let current = cursor.flatMap { ids.firstIndex(of: $0) } ?? (delta > 0 ? -1 : ids.count)
    cursor = ids[min(max(current + delta, 0), ids.count - 1)]
  }

  var control: Control? { controls.first { $0.id == cursor } }

  var cursorMessage: ChatMessage? {
    guard let chatWith, let cursor else { return nil }
    return conversations[chatWith]?.first { $0.id == cursor }
  }

  func copy(_ message: ChatMessage) {
    guard !message.unsent else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(message.text, forType: .string)
  }

  // Like Messages: Delete removes it from this Mac only, after asking.
  func delete(_ message: ChatMessage) {
    let name = friend(message.peer)?.displayName ?? message.peer
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Delete this message?")
    alert.informativeText = String(localized: "It’s removed from this Mac. \(name) keeps their copy.")
    alert.addButton(withTitle: String(localized: "Delete"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    if cursor == message.id { cursor = nil }
    request("delete", ["id": message.id])
    notifier.remove([message.id])
  }

  // One reaction each: the same emoji again takes yours back, another replaces it.
  func react(_ message: ChatMessage, _ emoji: String) {
    let mine = message.reactions?.first { $0.by == me?.handle }?.emoji
    request("react", ["id": message.id, "emoji": mine == emoji ? NSNull() : emoji])
  }

  func undoSend(_ message: ChatMessage) {
    request("unsend", ["id": message.id])
  }

  func tryAgain(_ message: ChatMessage) {
    request("retry", ["id": message.id])
  }

  func deleteConversation(_ handle: String) {
    let name = chatTitle(handle)
    NSApp.activate()
    let alert = NSAlert()
    if handle.hasPrefix("g:") {
      alert.messageText = String(localized: "Delete the conversation in \(name)?")
      alert.informativeText = String(localized: "All its messages are removed from this Mac. Everyone else keeps theirs.")
    } else {
      alert.messageText = String(localized: "Delete the conversation with \(name)?")
      alert.informativeText = String(localized: "All messages with \(name) are removed from this Mac. They keep their copy.")
    }
    alert.addButton(withTitle: String(localized: "Delete"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    cursor = nil
    request("chat.delete", ["handle": handle])
    notifier.removeThread(handle)
  }

  func showTab(_ next: Tab) {
    chatWith = nil
    profileOf = nil
    newChat = false
    showThemeEditor = false
    settingsPage = nil
    cursor = nil
    tab = next
  }

  // The tabs in order; Global only when it's shown.
  var tabs: [Tab] { prefs.showGlobal ? [.friends, .chats, .global, .add, .settings] : [.friends, .chats, .add, .settings] }

  func cycleTab(_ delta: Int) {
    let index = tabs.firstIndex(of: tab) ?? 0
    showTab(tabs[(index + delta + tabs.count) % tabs.count])
  }

  // The pointer moved, clicked or scrolled over the drawer: outlines go, and nothing stays
  // outlined for Return or Space to press unseen.
  func pointerUsed() {
    guard keyboardNav else { return }
    keyboardNav = false
    cursor = nil
  }

  func openProfile(_ handle: String) {
    if peek?.handle == handle { peek = nil }
    if handle != me?.handle { selected = handle }
    chatWith = nil
    profileOf = handle
    cursor = nil
  }

  // Handles are GitHub logins (checked by the protocol), so the address is always GitHub's.
  func loadAvatar(_ handle: String) {
    guard avatars[handle] == nil, avatarLoads.insert(handle).inserted,
      let url = URL(string: "https://github.com/\(handle).png?size=128")
    else { return }
    Task {
      let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
      guard let (data, response) = try? await URLSession.shared.data(for: request),
        (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data)
      else {
        avatarLoads.remove(handle)
        return
      }
      avatars[handle] = image
    }
  }

  // `at` opens it on that message instead of the newest (a search result).
  func openChat(_ handle: String, at message: String? = nil) {
    if peek?.handle == handle { peek = nil }
    if profileOf != handle { profileOf = nil }
    if message == nil { selected = handle }
    newChat = false
    jumpTo = message
    chatWith = handle
    cursor = nil
    request("history", message.map { ["with": handle, "around": $0] } ?? ["with": handle])
    markRead(handle)
  }

  // Return on the Chats tab: the outlined row, or from a field with nothing outlined, the first.
  func openSelected(orFirst: Bool) {
    let list = chatsList
    guard let item = keyboardNav ? selected.flatMap({ list.contains($0) ? $0 : nil }) : (orFirst ? list.first : nil)
    else { return }
    if item.hasPrefix("m:") {
      let id = String(item.dropFirst(2))
      guard let message = searchResults.first(where: { $0.id == id }) else { return }
      selected = item
      openChat(message.peer, at: id)
    } else if newGroup {
      togglePick(item)
    } else {
      openChat(item)
    }
  }

  func startNewChat() {
    showTab(.chats)
    newChatFilter = ""
    newChat = true
    newGroup = false
    selected = nil
  }

  func startNewGroup() {
    newGroup = true
    groupPicks = []
    groupName = ""
    selected = nil
  }

  func togglePick(_ handle: String) {
    if let index = groupPicks.firstIndex(of: handle) { groupPicks.remove(at: index) } else { groupPicks.append(handle) }
  }

  func createGroup() {
    let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
    var fields: [String: Any] = ["members": groupPicks]
    if !name.isEmpty { fields["name"] = String(name.prefix(64)) }
    request("group.create", fields)
  }

  func addToGroup(_ group: GroupInfo, _ handle: String) {
    request("group.add", ["group": group.id, "handle": handle])
  }

  func removeFromGroup(_ group: GroupInfo, _ handle: String) {
    request("group.remove", ["group": group.id, "handle": handle])
  }

  func leaveGroup(_ group: GroupInfo) {
    request("group.leave", ["group": group.id])
  }

  func renameGroup(_ group: GroupInfo, _ name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    request("group.rename", ["group": group.id, "name": String(name.prefix(64))])
  }

  func searchChats() {
    showTab(.chats)
    wantsSearchFocus = true
  }

  // Esc on the Chats tab: out of New chat, then out of search; false when there's neither.
  func leaveChatsMode() -> Bool {
    if newGroup {
      newGroup = false
    } else if newChat {
      newChat = false
    } else if !chatSearch.isEmpty {
      chatSearch = ""
    } else {
      return false
    }
    selected = nil
    return true
  }

  func updateSettings(_ change: (inout PrivacySettings) -> Void) {
    guard var next = settings else { return }
    change(&next)
    settings = next
    guard let data = try? JSONEncoder().encode(next),
      let object = try? JSONSerialization.jsonObject(with: data)
    else { return }
    request("settings.set", ["settings": object])
  }

  // Always send, never send, or ask: straight away after a crash, and in the drawer about
  // errors that aren't crashes (see checkWaitingErrors).
  private func handleReports() {
    checkWaitingErrors()
    guard reports.count > 0 else { return }
    switch prefs.crashReports {
    case "always": request("reports.send")
    case "never": request("reports.discard")
    default: if reports.crash, !askingAboutReports { askAboutReports() }
    }
  }

  // Errors are asked about once the oldest has waited three hours, so a burst is one question,
  // and at most once a day. A crash waiting is asked about by itself, and the errors go with it.
  private func checkWaitingErrors() {
    let now = Date.now
    askAboutErrors =
      prefs.crashReports == "ask" && reports.count > 0 && !reports.crash
      && reports.since.map { now.timeIntervalSince($0) >= 3 * 3600 } ?? false
      && prefs.reportsAnsweredAt.map { now.timeIntervalSince($0) >= 24 * 3600 } ?? true
  }

  func answerWaitingErrors(send: Bool, always: Bool = false) {
    if always { prefs.crashReports = "always" }
    prefs.reportsAnsweredAt = .now
    askAboutErrors = false
    waitingReports = nil
    request(send ? "reports.send" : "reports.discard")
  }

  private func askAboutReports() {
    askingAboutReports = true
    defer { askingAboutReports = false }
    let previous = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Margin quit unexpectedly")
    alert.informativeText = String(
      localized: "Send a report so it can be fixed? It has the app and macOS versions, what went wrong and recent background log lines. Paths, names, repos and messages are removed first; it never includes your code, prompts or chats.")
    alert.addButton(withTitle: String(localized: "Send Report"))
    alert.addButton(withTitle: String(localized: "Don’t Send"))
    alert.showsSuppressionButton = true
    alert.suppressionButton?.title = String(localized: "Always send reports")
    let send = alert.runModal() == .alertFirstButtonReturn
    if send, alert.suppressionButton?.state == .on { prefs.crashReports = "always" }
    prefs.reportsAnsweredAt = .now
    request(send ? "reports.send" : "reports.discard")
    previous?.activate()
  }

  // Margin's own alerts or macOS notifications; macOS has no glow, so that becomes the name.
  func setAlerts(_ mode: String) {
    prefs.alerts = mode
    guard mode == "macos" else { return }
    if prefs.alert == "glow" { prefs.alert = "name" }
    notifier.ask()
  }
}
