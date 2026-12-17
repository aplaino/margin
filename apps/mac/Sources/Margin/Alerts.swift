import Foundation

// What a macOS notification for a message says. One thread per friend, so Notification Center
// stacks each conversation.
struct NotificationContent: Equatable {
  var id: String
  var thread: String
  var title: String
  var subtitle: String
  var body: String
  // Only the first of a burst plays a sound, as in Messages.
  var sound: Bool
}

// How a new message calls for attention: never more than one of these.
enum MessageAlert: Equatable {
  case quiet
  // Margin's own, glow only (or with the drawer open): the strip pulses.
  case pulse
  // Margin's own: the strip pulses and the tab slides out beside it.
  case peek(Peek)
  // Margin's own, later in a burst: the tab shows this newest message, without pulsing again.
  case update(Peek)
  case notify(NotificationContent)

  // Starts a burst: anything but silence, a tab update, or a notification without a sound.
  var loud: Bool {
    switch self {
    case .quiet, .update: false
    case .notify(let content): content.sound
    default: true
    }
  }
}

enum Alerts {
  // In a burst from one friend, Margin's own alerts show once in this long and macOS
  // notifications play one sound; every message still counts as unread.
  static let burst: TimeInterval = 30
  // A group shakes Margin at most once in this long, however many of its members nudge.
  static let groupShakeEvery: TimeInterval = 8

  // Whether a nudge shakes Margin: Settings → Notifications → Nudges on Shake and alerts not
  // paused. margind already keeps at most one from each friend (or member, in each group)
  // every 8 seconds; `lastShake` is when this group last shook it.
  static func shakes(_ message: ChatMessage, setting: String, paused: Bool, lastShake: Date? = nil, now: Date = .now) -> Bool {
    guard message.nudge, message.incoming, setting == "shake", !paused else { return false }
    guard message.inGroup, let lastShake else { return true }
    return now.timeIntervalSince(lastShake) >= groupShakeEvery
  }

  // `mode` is Settings → Notifications' choice ("margin" or "macos"), `content` what alerts
  // show ("preview", "name" or "glow"). macOS notifications that aren't allowed fall back to
  // Margin's own alerts. `lastAlert` is the last loud one from this friend. With `reaction`,
  // it's their reaction to your `message`.
  static func decide(
    _ message: ChatMessage, reaction: String? = nil, from friend: Friend?, title: String? = nil, mode: String,
    content: String, allowed: Bool, paused: Bool, reading: Bool, expanded: Bool, lastAlert: Date?, now: Date
  ) -> MessageAlert {
    if paused || reading { return .quiet }
    // A very large nudge always gets through (margind keeps one every 2 minutes at most).
    let inBurst = !message.bigNudge && (lastAlert.map { now.timeIntervalSince($0) < burst } ?? false)
    let name = title ?? friend?.displayName ?? message.peer
    let text = reaction.map { reactionText($0, to: message) } ?? (message.nudge ? nudgeText(message) : message.text)
    let id = reaction.map { "\(message.id).\($0)" } ?? message.id
    // Every message gets one, so the friend's thread holds the whole conversation.
    if mode == "macos", allowed {
      let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let hidden = reaction == nil ? String(localized: "New message") : String(localized: "Reacted to your message")
      return .notify(
        NotificationContent(
          id: id, thread: message.peer, title: name, subtitle: friend.map { doing($0.presence, who: Format.firstName($0.displayName)) } ?? "",
          body: content == "preview" && !words.isEmpty ? clip(words, 300) : hidden,
          sound: !inBurst))
    }
    if content == "glow" || expanded { return inBurst ? .quiet : .pulse }
    let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    let words = line.trimmingCharacters(in: .whitespaces)
    let peek = Peek(id: id, handle: message.peer, name: name, preview: content == "preview" && !words.isEmpty ? clip(words, 60) : nil)
    return inBurst ? .update(peek) : .peek(peek)
  }

  // What they're doing, as they share it with you; nothing when it would only say online or idle.
  static func doing(_ presence: Presence, who: String) -> String {
    guard presence.status != "offline", let activity = presence.activity, activity.tool != nil || activity.project != nil
    else { return "" }
    return Format.what(presence, who: who)
  }

  // A nudge after the sender's name in the tab or notification: "sent you a nudge", or in a
  // group (titled "Maya in Weekend hack") "nudged the group".
  private static func nudgeText(_ m: ChatMessage) -> String {
    switch (m.inGroup, m.bigNudge) {
    case (false, false): String(localized: "sent you a nudge")
    case (false, true): String(localized: "sent you a very large nudge")
    case (true, false): String(localized: "nudged the group")
    case (true, true): String(localized: "sent the group a very large nudge")
    }
  }

  // After the reactor's name: "reacted 🔥 to “tests pass”", with the first line of yours.
  private static func reactionText(_ emoji: String, to message: ChatMessage) -> String {
    let line = message.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    return String(localized: "reacted \(emoji) to “\(clip(line.trimmingCharacters(in: .whitespaces), 40))”")
  }

  private static func clip(_ text: String, _ length: Int) -> String {
    text.count > length ? text.prefix(length) + "…" : text
  }
}

// Who coming online gets a note beside the strip (Settings → Notifications → Friends coming
// online), kept quiet: not someone back within a quarter of an hour (sleep, flaky Wi-Fi), at
// most once an hour each, nobody in the minute after Margin starts, reconnects or the Mac
// wakes (everyone already online would look new), and at most three notes a minute.
struct Arrivals {
  static let flap: TimeInterval = 15 * 60
  static let perFriend: TimeInterval = 60 * 60
  static let perMinute = 3
  static let settle: TimeInterval = 60
  // Arrivals this close together show as one note.
  static let batch: TimeInterval = 3

  var wentOffline: [String: Date] = [:]
  var shown: [String: Date] = [:]
  var notes: [Date] = []
  var quietUntil = Date.distantPast

  mutating func settle(from now: Date) { quietUntil = now.addingTimeInterval(Self.settle) }

  mutating func left(_ handle: String, at now: Date) { wentOffline[handle] = now }

  // Whether this friend coming online is worth a note.
  mutating func arrived(_ handle: String, at now: Date) -> Bool {
    let away = wentOffline.removeValue(forKey: handle)
    if now < quietUntil { return false }
    if let away, now.timeIntervalSince(away) < Self.flap { return false }
    if let last = shown[handle], now.timeIntervalSince(last) < Self.perFriend { return false }
    return true
  }

  // One note for these (gathered over `batch`), if the minute's allowance has room.
  mutating func show(_ handles: [String], at now: Date) -> Bool {
    notes.removeAll { now.timeIntervalSince($0) >= 60 }
    guard !handles.isEmpty, notes.count < Self.perMinute else { return false }
    notes.append(now)
    for handle in handles { shown[handle] = now }
    return true
  }
}
