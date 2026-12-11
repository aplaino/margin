import Foundation

// Mirrors the local protocol in packages/protocol/src/local.ts (pushes from margind).

struct Project: Codable, Equatable {
  var visibility: String
  var repo: String?
  // A private project's name, as they chose it.
  var name: String?
}

struct Activity: Codable, Equatable {
  var tool: String?
  var model: String?
  var project: Project?
  var since: Double?
  // Strings, so a value from a newer margind never fails decoding.
  var state: String?
  // When the turn reached `state`, to the minute.
  var stateAt: Double?
  var work: String?
  var agents: Int?
}

struct Stats: Codable, Equatable {
  var today: Double?
  var week: Double?
  var daily: [Double]?
  var minutes: Int?
  var days: Int?
  var promptsToday: Double?
  var promptsWeek: Double?
  var prompts: Double?
  var sessions: Int?
  var longest: Int?
  var tool: String?
  var model: String?
}

// The song playing in Spotify or Music on their Mac. `app` is "spotify" or "music"; only a
// Spotify track has an id, which makes it a link.
struct Listening: Codable, Equatable {
  var title: String
  var artist: String?
  var app: String?
  var spotify: String?
}

struct Presence: Codable, Equatable {
  var status: String
  var activity: Activity?
  // Their other coding sessions open at the same time.
  var others: [Activity]?
  var listening: Listening?
  var tokens: Double?
  var stats: Stats?
  var at: Double
}

struct Friend: Codable, Equatable, Identifiable {
  var handle: String
  var name: String?
  var presence: Presence
  var lastSeenAt: Double
  var unread: Int
  var id: String { handle }
  var displayName: String { name ?? handle }
  var isOnline: Bool { presence.status != "offline" }
}

// Someone's reaction to a message: one emoji each.
struct Reaction: Codable, Equatable {
  var by: String
  var emoji: String
}

struct ChatMessage: Codable, Equatable, Identifiable {
  var id: String
  var peer: String
  var direction: String
  var text: String
  var sentAt: Double
  var state: String?
  var readAt: Double?
  var preview: LinkPreview?
  // "nudge" for a nudge, "event" for a line about a group (both with empty text).
  var kind: String?
  // A very large nudge (the wave held down).
  var big: Bool?
  // In a group: who sent it, a line's details, and who has read yours.
  var from: String?
  var event: GroupEvent?
  var readBy: [String]?
  // Who reacted with what, yours included, oldest first.
  var reactions: [Reaction]?
  var incoming: Bool { direction == "in" }
  var isEvent: Bool { kind == "event" }
  var inGroup: Bool { peer.hasPrefix("g:") }
  var nudge: Bool { kind == "nudge" }
  var bigNudge: Bool { nudge && big == true }
  var unsent: Bool { state == "unsent" }
  // The server refused it: Not Delivered, with Try Again.
  var failed: Bool { state == "failed" }
  // Your own, delivered to the server, not yet unsent, and sent within the last day.
  var canUndoSend: Bool { !incoming && !unsent && !failed && Date.now.timeIntervalSince1970 * 1000 - sentAt < 24 * 3600 * 1000 }
  // Text that's still there; nudges and lines about a group take no reactions.
  var canReact: Bool { kind == nil && !unsent && !failed }
}

// A line in a group's chat about the group itself.
struct GroupEvent: Codable, Equatable {
  var t: String
  var by: String?
  var who: [String]?
  var name: String?
}

struct GroupInfo: Codable, Equatable, Identifiable {
  var id: String
  var name: String?
  // You included; empty once you've left or been removed.
  var members: [String]
  var active: Bool
  var unread: Int
  var peer: String { "g:\(id)" }
}

struct Share: Codable, Equatable {
  var tool: Bool
  var model: Bool
  var repo: Bool
  var time: Bool
  var tokens: Bool
  // Missing from an older margind, which means on.
  var prompts: Bool?
  var state: Bool?
  var work: Bool?
  var agents: Bool?
  var listening: Bool?
  var spotify: Bool?
  var music: Bool?
}

struct PrivacySettings: Codable, Equatable {
  var invisible: Bool
  var share: Share
  var repos: [String: String]
  var audience: String
  var closeFriends: [String]
  // Missing from an older margind, which means on.
  var findable: Bool?
  var readReceipts: Bool?
  var linkPreviews: Bool?
  var projectNames: [String: String]?
}

struct LinkPreview: Codable, Equatable {
  var url: String
  var title: String
  var detail: String?
  var site: String?
  // A small JPEG, base64.
  var image: String?
}

struct ToolState: Codable, Equatable, Identifiable {
  var tool: String
  var found: Bool
  var connected: Bool
  var id: String { tool }
}

struct Requests: Codable, Equatable {
  var incoming: [String]
  var outgoing: [String]
}

struct SelfInfo: Codable, Equatable {
  var handle: String?
  var name: String?
  // What close friends see, and what everyone else sees.
  var presence: Presence?
  var basic: Presence?
  var tokens: Double
  var connection: String
  var protocol_: Int

  enum CodingKeys: String, CodingKey {
    case handle, name, presence, basic, tokens, connection
    case protocol_ = "protocol"
  }
}

// A message in Global, the public room. `from` is a handle; not end-to-end encrypted.
struct GlobalMessage: Codable, Equatable, Identifiable {
  var id: String
  var from: String
  var name: String?
  var text: String
  var sentAt: Double
  var reactions: [Reaction]?
  var displayName: String { name ?? from }
}

// A private project open now or already named. `key` and `label` stay on this Mac.
struct LocalProject: Decodable, Equatable, Identifiable {
  var key: String
  var label: String
  var open: Bool
  var name: String?
  var id: String { key }
}

struct ResultData: Decodable {
  var note: String?
  var id: String?
  // A group just made.
  var group: String?
  // Find friends, blocked handles, and a friend's safety number.
  var people: [Person]?
  var blocked: [String]?
  var handle: String?
  var safety: String?
  // The reports waiting on this Mac, exactly as they'd be sent.
  var reports: [WaitingReport]?
  // Private projects to name in Settings.
  var projects: [LocalProject]?
  // Global's history, oldest first.
  var global: [GlobalMessage]?
  // Messages found by search on the Chats tab, and what was searched for.
  var query: String?
  var messages: [ChatMessage]?
}

struct WaitingReport: Decodable {
  var version: String
  var os: String
  var kind: String
  var what: String
  var detail: String
}

// Someone in Find friends.
struct Person: Codable, Equatable, Identifiable {
  var handle: String
  var name: String?
  var requested: Bool
  var id: String { handle }
  var displayName: String { name ?? handle }
}

enum Push {
  case selfInfo(SelfInfo)
  case loginCode(userCode: String, verificationUri: String)
  case loginDone
  case loginFailed(String)
  case signedInElsewhere
  case settings(PrivacySettings)
  case tools([ToolState])
  case roster([Friend])
  case requests(Requests)
  case global(GlobalMessage)
  // Someone's reaction to a Global message changed (nil: taken back).
  case globalReaction(id: String, by: String, emoji: String?)
  case message(ChatMessage)
  // Someone reacted to your message: alerts like a message.
  case reacted(ChatMessage, Reaction)
  case history(with: String, messages: [ChatMessage])
  // The newest message in each chat, most recent first.
  case chats([ChatMessage])
  case groups([GroupInfo])
  case result(op: String, ok: Bool, data: ResultData?, error: String?)
  // Your account export, pretty-printed for saving to a file.
  case export(Data)
  // Crash and error reports waiting on this Mac, and when the oldest was kept.
  case reports(count: Int, crash: Bool, since: Date?)
  // Answered with a pong from the main thread, so margind can tell when it stops (a hang).
  case ping(Int)

  private struct Envelope: Decodable {
    var type: String
    var state: String?
    var userCode: String?
    var verificationUri: String?
    var error: String?
    var op: String?
    var ok: Bool?
    var n: Int?
  }
  private struct SettingsPayload: Decodable { var settings: PrivacySettings }
  private struct ToolsPayload: Decodable { var tools: [ToolState] }
  private struct RosterPayload: Decodable { var friends: [Friend] }
  private struct RequestsPayload: Decodable { var requests: Requests }
  private struct GlobalPayload: Decodable { var message: GlobalMessage }
  private struct MessagePayload: Decodable { var message: ChatMessage }
  private struct ReactedPayload: Decodable {
    var message: ChatMessage
    var by: String
    var emoji: String
  }
  private struct GlobalReactionPayload: Decodable {
    var id: String
    var by: String
    var emoji: String?
  }
  private struct ChatsPayload: Decodable { var chats: [ChatMessage] }
  private struct GroupsPayload: Decodable { var groups: [GroupInfo] }
  private struct HistoryPayload: Decodable {
    var with: String
    var messages: [ChatMessage]
  }
  private struct ResultPayload: Decodable { var data: ResultData? }
  private struct ReportsPayload: Decodable {
    var count: Int
    var crash: Bool
    var since: Double?
  }

  static func decode(_ data: Data) -> Push? {
    let decoder = JSONDecoder()
    guard let envelope = try? decoder.decode(Envelope.self, from: data) else { return nil }
    func payload<T: Decodable>(_ type: T.Type) -> T? { try? decoder.decode(T.self, from: data) }
    switch envelope.type {
    case "self":
      return payload(SelfInfo.self).map(Push.selfInfo)
    case "login":
      switch envelope.state {
      case "code":
        guard let code = envelope.userCode, let uri = envelope.verificationUri else { return nil }
        return .loginCode(userCode: code, verificationUri: uri)
      case "done": return .loginDone
      case "elsewhere": return .signedInElsewhere
      default: return .loginFailed(envelope.error ?? "Sign-in failed")
      }
    case "settings": return payload(SettingsPayload.self).map { .settings($0.settings) }
    case "tools": return payload(ToolsPayload.self).map { .tools($0.tools) }
    case "roster": return payload(RosterPayload.self).map { .roster($0.friends) }
    case "requests": return payload(RequestsPayload.self).map { .requests($0.requests) }
    case "global": return payload(GlobalPayload.self).map { .global($0.message) }
    case "global.reaction":
      return payload(GlobalReactionPayload.self).map { .globalReaction(id: $0.id, by: $0.by, emoji: $0.emoji) }
    case "message": return payload(MessagePayload.self).map { .message($0.message) }
    case "reacted": return payload(ReactedPayload.self).map { .reacted($0.message, Reaction(by: $0.by, emoji: $0.emoji)) }
    case "history": return payload(HistoryPayload.self).map { .history(with: $0.with, messages: $0.messages) }
    case "chats": return payload(ChatsPayload.self).map { .chats($0.chats) }
    case "groups": return payload(GroupsPayload.self).map { .groups($0.groups) }
    case "reports":
      return payload(ReportsPayload.self).map {
        .reports(count: $0.count, crash: $0.crash, since: $0.since.map { Date(timeIntervalSince1970: $0 / 1000) })
      }
    case "ping": return envelope.n.map(Push.ping)
    case "result":
      if envelope.op == "account.export", envelope.ok == true,
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        let export = object["data"],
        let pretty = try? JSONSerialization.data(withJSONObject: export, options: [.prettyPrinted, .sortedKeys])
      {
        return .export(pretty)
      }
      return .result(
        op: envelope.op ?? "", ok: envelope.ok ?? false,
        data: payload(ResultPayload.self)?.data, error: envelope.error)
    default: return nil
    }
  }
}
