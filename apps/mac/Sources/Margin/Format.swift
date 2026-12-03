import Foundation

// The unit or notation your own token total is shown in (Settings → General).
enum TokenUnit: String, CaseIterable {
  case exact, auto, k, m, b, t, lakh, crore
  // Antimatter Dimensions' notations (Notations.swift), then its community ones.
  case engineering, letters, emoji, logarithm, brackets, infinity, roman, dots, zalgo, hex, imperial, clock, prime, shi
  case blind, all
  case greek, omega, japanese, chinese, elemental, binary, hexadecimal, english, flags, yesNo, emojier, tritetrated
  case precisePrime

  var title: LocalizedStringResource {
    switch self {
    case .exact: "Exact"
    case .auto: "Auto"
    case .k: "Thousands (K)"
    case .m: "Millions (M)"
    case .b: "Billions (B)"
    case .t: "Trillions (T)"
    case .lakh: "Lakh (L)"
    case .crore: "Crore (Cr)"
    case .engineering: "Engineering"
    case .letters: "Letters"
    case .emoji: "Emoji"
    case .logarithm: "Logarithm"
    case .brackets: "Brackets"
    case .infinity: "Infinity"
    case .roman: "Roman"
    case .dots: "Dots"
    case .zalgo: "Zalgo"
    case .hex: "Hex"
    case .imperial: "Imperial"
    case .clock: "Clock"
    case .prime: "Prime"
    case .shi: "Shi"
    case .blind: "Blind"
    case .all: "All"
    case .greek: "Greek Letters"
    case .omega: "Omega"
    case .japanese: "Japanese"
    case .chinese: "Chinese"
    case .elemental: "Elemental"
    case .binary: "Binary"
    case .hexadecimal: "Hexadecimal"
    case .english: "English"
    case .flags: "Flags"
    case .yesNo: "Yes/No"
    case .emojier: "Emojier"
    case .tritetrated: "Tritetrated"
    case .precisePrime: "Precise Prime"
    }
  }

  var scale: (divisor: Double, suffix: String)? {
    switch self {
    case .k: (1e3, "K")
    case .m: (1e6, "M")
    case .b: (1e9, "B")
    case .t: (1e12, "T")
    case .lakh: (1e5, "L")
    case .crore: (1e7, "Cr")
    default: nil
    }
  }
}

enum Format {
  // Your own total: every digit, in a fixed unit, or as 1.19 × 10⁸.
  static func total(_ value: Double?, unit: TokenUnit, scientific: Bool) -> String {
    let value = max(value ?? 0, 0)
    if scientific {
      guard value > 0 else { return "0" }
      // "1.19e+08" → "1.19 × 10⁸"
      let parts = String(format: "%.2e", value).split(separator: "e")
      let exponent = String(Int(parts[1]) ?? 0)
      let superscript = String(exponent.map { Array("⁰¹²³⁴⁵⁶⁷⁸⁹")[Int(String($0)) ?? 0] })
      return "\(parts[0]) × 10\(superscript)"
    }
    if let notation = Notations.format(value, unit) { return notation }
    guard let (divisor, suffix) = unit.scale else {
      return unit == .exact ? String(Int(value)) : tokens(value)
    }
    let scaled = value / divisor
    if scaled == 0 { return "0" + suffix }
    if scaled >= 1 {
      let rounded = (scaled * 10).rounded(.down) / 10
      return (rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)) + suffix
    }
    // Under one unit: enough decimals for three significant digits, like 0.000119T.
    let decimals = Int((-log10(scaled)).rounded(.up)) + 2
    return String(format: "%.\(decimals)f", scaled) + suffix
  }

  static func tokens(_ value: Double?) -> String {
    guard let value, value > 0 else { return "0" }
    func short(_ v: Double, _ suffix: String) -> String {
      let rounded = (v * 10).rounded(.down) / 10
      return (rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)) + suffix
    }
    if value >= 1_000_000_000 { return short(value / 1_000_000_000, "B") }
    if value >= 1_000_000 { return short(value / 1_000_000, "M") }
    if value >= 1_000 { return short(value / 1_000, "K") }
    return String(Int(value))
  }

  static func tool(_ id: String?) -> String {
    switch id {
    case "claude-code": "Claude Code"
    case "codex": "Codex"
    case "opencode": "OpenCode"
    case "gemini-cli": "Gemini CLI"
    case "qwen-code": "Qwen Code"
    case "factory": "Factory"
    case "codebuddy": "CodeBuddy"
    case "qoder": "Qoder"
    case "kimi-code": "Kimi Code"
    case "cursor": "Cursor"
    case "ollama": "Ollama"
    case "lm-studio": "LM Studio"
    case "shell": String(localized: "terminal")
    default: id ?? ""
    }
  }

  // "3h 4m", in the language's own short units.
  static func duration(since ms: Double, now: Date = .now) -> String {
    let minutes = max(0, Int((now.timeIntervalSince1970 * 1000 - ms) / 60_000))
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = minutes < 60 ? [.minute] : [.hour, .minute]
    formatter.unitsStyle = .abbreviated
    formatter.zeroFormattingBehavior = .pad
    return formatter.string(from: TimeInterval(minutes * 60)) ?? ""
  }

  static func ago(_ ms: Double, now: Date = .now) -> String {
    guard ms > 0 else { return "" }
    let minutes = max(0, Int((now.timeIntervalSince1970 * 1000 - ms) / 60_000))
    if minutes < 1 { return String(localized: "just now") }
    if minutes < 60 { return String(localized: "\(minutes)m ago") }
    if minutes < 60 * 24 { return String(localized: "\(minutes / 60)h ago") }
    return String(localized: "\(minutes / (60 * 24))d ago")
  }

  // In the time zone the Mac is in now, so a message's time follows you when you travel.
  static func time(_ ms: Double, in zone: TimeZone = .current, now: Date = .now) -> String {
    let date = Date(timeIntervalSince1970: ms / 1000)
    var calendar = Calendar.current
    calendar.timeZone = zone
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    let formatter = DateFormatter()
    formatter.timeZone = zone
    if days <= 1 {
      formatter.doesRelativeDateFormatting = true
      formatter.dateStyle = days == 0 ? .none : .short
      formatter.timeStyle = .short
      let time = formatter.string(from: date)
      return days == 0 ? String(localized: "Today \(time)") : time
    }
    // As in Messages: the weekday within the last week, then the date (with the year, from
    // another year).
    let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    formatter.setLocalizedDateFormatFromTemplate(days < 7 ? "EEEEjmm" : sameYear ? "EEEMMMdjmm" : "EEEMMMdyjmm")
    return formatter.string(from: date)
  }

  private static func sameDay(_ a: Date, _ b: Date, in zone: TimeZone) -> Bool {
    var calendar = Calendar.current
    calendar.timeZone = zone
    return calendar.isDate(a, inSameDayAs: b)
  }

  // "editing · Claude Code · maya/tidepool-ui", "idle · OpenCode · private project", "online"
  static func what(_ presence: Presence) -> String {
    String(whatText(presence).characters)
  }

  // The same, with a public repo as a link to it on GitHub, and "+2 more" for their other
  // sessions unless they're listed separately (the profile).
  static func whatText(_ presence: Presence, more: Bool = true) -> AttributedString {
    if presence.status == "offline" { return AttributedString(String(localized: "offline")) }
    let idle = presence.status == "idle"
    let state = idle ? String(localized: "idle") : String(localized: "online")
    guard let activity = presence.activity else { return AttributedString(state) }
    var parts: [AttributedString] = []
    if idle {
      parts.append(AttributedString(state))
    } else if let turn = turn(activity) {
      parts.append(AttributedString(turn))
    }
    if let tool = activity.tool { parts.append(AttributedString(Format.tool(tool))) }
    if let project = activity.project {
      if project.visibility == "public", let repo = project.repo {
        var link = AttributedString(repo)
        link.link = githubURL(repo)
        parts.append(link)
      } else {
        parts.append(AttributedString(
          project.visibility == "public" ? String(localized: "public repo") : String(localized: "private project")))
      }
    }
    if more, let count = presence.others?.count, count > 0 {
      parts.append(AttributedString(String(localized: "+\(count) more")))
    }
    guard var text = parts.first else { return AttributedString(state) }
    for part in parts.dropFirst() { text += AttributedString(" · ") + part }
    return text
  }

  // A line about a group. Your own actions, and what happened to you, are sentences of their
  // own, so each language can say them its own way.
  static func event(_ e: GroupEvent, me: String?, name: (String) -> String) -> String {
    let byMe = e.by != nil && e.by == me
    let by = e.by.map(name) ?? ""
    let who = e.who ?? []
    let onlyMe = who.count == 1 && who.first == me
    let whom = ListFormatter.localizedString(byJoining: who.map(name))
    switch e.t {
    case "created": return byMe ? String(localized: "You made the group") : String(localized: "\(by) made the group")
    case "added":
      if byMe { return String(localized: "You added \(whom)") }
      if e.by == nil { return String(localized: "\(whom) joined") }
      return onlyMe ? String(localized: "\(by) added you") : String(localized: "\(by) added \(whom)")
    case "removed":
      if byMe { return String(localized: "You removed \(whom)") }
      if onlyMe { return e.by == nil ? String(localized: "You were removed") : String(localized: "\(by) removed you") }
      return String(localized: "\(by) removed \(whom)")
    case "left": return byMe ? String(localized: "You left") : String(localized: "\(by) left")
    case "renamed":
      let title = e.name ?? ""
      return byMe ? String(localized: "You renamed the group \(title)") : String(localized: "\(by) renamed the group \(title)")
    default: return ""
    }
  }

  // A group's last message on one line in the Chats tab: "Maya: …", "You: …", or the line.
  // A nudge's line in the chat: "Maya sent you a nudge", "You nudged the group".
  static func nudge(_ m: ChatMessage, name: String) -> String {
    switch (m.incoming, m.inGroup, m.bigNudge) {
    case (true, false, false): String(localized: "\(name) sent you a nudge")
    case (true, false, true): String(localized: "\(name) sent you a very large nudge")
    case (false, false, false): String(localized: "You sent a nudge")
    case (false, false, true): String(localized: "You sent a very large nudge")
    case (true, true, false): String(localized: "\(name) nudged the group")
    case (true, true, true): String(localized: "\(name) sent the group a very large nudge")
    case (false, true, false): String(localized: "You nudged the group")
    case (false, true, true): String(localized: "You sent the group a very large nudge")
    }
  }

  static func groupPreview(_ m: ChatMessage, me: String?, name: (String) -> String) -> String {
    if let event = m.event { return Format.event(event, me: me, name: name) }
    if m.nudge, !m.unsent { return nudge(m, name: name(m.from ?? "")) }
    let sender = m.incoming ? name(m.from ?? "") : nil
    if m.unsent {
      return sender.map { String(localized: "\($0) unsent a message") } ?? String(localized: "You unsent a message")
    }
    let text = m.text.replacingOccurrences(of: "\n", with: " ")
    return sender.map { "\($0): \(text)" } ?? String(localized: "You: \(text)")
  }

  // Where their agent's turn is: "editing", "working", "needs approval", "waiting for you".
  static func turn(_ activity: Activity) -> String? {
    switch activity.state {
    case "approval": return String(localized: "needs approval")
    case "waiting": return String(localized: "waiting for you")
    case "working":
      switch activity.work {
      case "read": return String(localized: "reading")
      case "edit": return String(localized: "editing")
      case "run": return String(localized: "running commands")
      case "web": return String(localized: "on the web")
      case "browser": return String(localized: "in the browser")
      case "agents": return String(localized: "running agents")
      default: return String(localized: "working")
      }
    default: return nil
    }
  }

  // Only an owner/name that a GitHub repo could have; anything else gets no link.
  // "♪ Midnight City — M83"; a Spotify track links to it.
  static func listening(_ song: Listening) -> AttributedString {
    var text = AttributedString("♪ " + (song.artist.map { "\(song.title) — \($0)" } ?? song.title))
    text.link = spotifyURL(song.spotify)
    return text
  }

  // Built only from a track id of Spotify's own 22 letters and digits.
  static func spotifyURL(_ id: String?) -> URL? {
    guard let id, id.wholeMatch(of: #/[0-9A-Za-z]{22}/#) != nil else { return nil }
    return URL(string: "https://open.spotify.com/track/\(id)")
  }

  static func githubURL(_ repo: String) -> URL? {
    guard repo.wholeMatch(of: #/[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}/#) != nil else { return nil }
    return URL(string: "https://github.com/\(repo)")
  }

  // When a friend read your message: "2:14 PM" today, otherwise "Yesterday" or the date.
  static func readTime(_ ms: Double, in zone: TimeZone = .current, now: Date = .now) -> String {
    let date = Date(timeIntervalSince1970: ms / 1000)
    let formatter = DateFormatter()
    formatter.timeZone = zone
    formatter.doesRelativeDateFormatting = true
    let today = sameDay(date, now, in: zone)
    formatter.dateStyle = today ? .none : .short
    formatter.timeStyle = today ? .short : .none
    return formatter.string(from: date)
  }

  // A new stretch of conversation starts with the first message, after an hour's quiet, or on
  // a new day; the chat shows when each began.
  static let segmentGap: Double = 3_600_000

  static func startsSegment(_ ms: Double, after previous: Double?, in zone: TimeZone = .current) -> Bool {
    guard let previous else { return true }
    let date = Date(timeIntervalSince1970: ms / 1000)
    return ms - previous >= segmentGap || !sameDay(Date(timeIntervalSince1970: previous / 1000), date, in: zone)
  }

  // A search result on one line: from a few words before the match ("…" when cut), with the
  // match in bold.
  static func snippet(_ text: String, matching query: String, before: Int = 20) -> AttributedString {
    let line = text.replacingOccurrences(of: "\n", with: " ")
    guard !query.isEmpty, let match = line.range(of: query, options: .caseInsensitive) else {
      return AttributedString(line)
    }
    let start = line.index(match.lowerBound, offsetBy: -before, limitedBy: line.startIndex) ?? line.startIndex
    var found = AttributedString(line[match])
    found.inlinePresentationIntent = .stronglyEmphasized
    return AttributedString((start > line.startIndex ? "…" : "") + line[start..<match.lowerBound]) + found
      + AttributedString(line[match.upperBound...])
  }

  // "1.2M · 8.4M wk · 14h · 9/14d": tokens today and this week, time in a tool this week,
  // active days of the last 14. Each part only if they share it.
  static func stats(_ presence: Presence) -> String {
    guard let stats = presence.stats else { return "" }
    var parts: [String] = []
    if let today = stats.today { parts.append(tokens(today)) }
    if let week = stats.week { parts.append(String(localized: "\(tokens(week)) wk")) }
    if let minutes = stats.minutes { parts.append(hours(minutes)) }
    if let days = stats.days { parts.append(String(localized: "\(days)/14d")) }
    return parts.joined(separator: " · ")
  }

  // Minutes under an hour, then whole hours: "45m", "14h".
  static func hours(_ minutes: Int) -> String {
    minutes < 60 ? String(localized: "\(minutes)m") : String(localized: "\(minutes / 60)h")
  }

  // "3h 12m", "47m".
  static func hoursMinutes(_ minutes: Int) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = minutes < 60 ? [.minute] : [.hour, .minute]
    formatter.unitsStyle = .abbreviated
    return formatter.string(from: TimeInterval(minutes * 60)) ?? ""
  }

  // "claude-opus-5-5 · 3h 4m · 3 agents"
  static func detail(_ presence: Presence, now: Date = .now) -> String {
    var parts: [String] = []
    if let model = presence.activity?.model { parts.append(model) }
    if let since = presence.activity?.since { parts.append(duration(since: since, now: now)) }
    if let agents = presence.activity?.agents, agents > 0 {
      parts.append(String(localized: "\(agents) agents"))
    }
    return parts.joined(separator: " · ")
  }
}
