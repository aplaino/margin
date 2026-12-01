import Foundation
import Testing

@testable import Margin

@Suite struct FormatTests {
  @Test func tokens() {
    #expect(Format.tokens(nil) == "0")
    #expect(Format.tokens(0) == "0")
    #expect(Format.tokens(999) == "999")
    #expect(Format.tokens(1_234) == "1.2K")
    #expect(Format.tokens(1_000_000) == "1M")
    #expect(Format.tokens(48_190_000) == "48.1M")
    #expect(Format.tokens(2_500_000_000) == "2.5B")
  }

  // A stretch of conversation begins with the first message, after an hour's quiet, or at
  // midnight where the Mac is.
  @Test func segments() {
    let london = TimeZone(identifier: "Europe/London")!
    let noon = 1_795_435_200_000.0  // 12:00 in London
    let minute = 60_000.0
    #expect(Format.startsSegment(noon, after: nil, in: london))
    #expect(!Format.startsSegment(noon + 59 * minute, after: noon, in: london))
    #expect(Format.startsSegment(noon + 60 * minute, after: noon, in: london))
    let beforeMidnight = noon + 11 * 60 * minute + 50 * minute  // 23:50
    #expect(Format.startsSegment(beforeMidnight + 20 * minute, after: beforeMidnight, in: london))
  }

  // Today, then the weekday within the last week, then the date; the year only from another year.
  @Test func separatorTimes() {
    let london = TimeZone(identifier: "Europe/London")!
    let now = Date(timeIntervalSince1970: 1_795_435_200)  // Mon 23 Nov 2026, 12:00 in London
    let day = 86_400_000.0
    let at = now.timeIntervalSince1970 * 1000
    func named(_ template: String, _ ms: Double) -> String {
      let f = DateFormatter()
      f.timeZone = london
      f.setLocalizedDateFormatFromTemplate(template)
      return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
    #expect(Format.time(at - 60_000, in: london, now: now).hasPrefix("Today"))
    #expect(Format.time(at - 3 * day, in: london, now: now).contains(named("EEEE", at - 3 * day)))
    let month = Format.time(at - 30 * day, in: london, now: now)
    #expect(month.contains(named("MMM", at - 30 * day)) && !month.contains("2026"))
    #expect(Format.time(at - 400 * day, in: london, now: now).contains("2025"))
  }

  // The match keeps its own case and is the only bold run; a long lead-in is cut to "…".
  @Test func searchSnippet() {
    let short = Format.snippet("the Big\nfixtures", matching: "big")
    #expect(String(short.characters) == "the Big fixtures")
    let bold = short.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
    #expect(bold.map { String(short[$0.range].characters) } == ["Big"])
    let long = Format.snippet("one two three four five six seven big", matching: "BIG", before: 6)
    #expect(String(long.characters) == "…seven big")
    #expect(String(Format.snippet("no match", matching: "zzz").characters) == "no match")
  }

  // Sent at 11:30 PM in Toronto (4:30 AM in London) and seen an hour later: yesterday's
  // message in Toronto, today's in London.
  @Test func timesFollowTheTimeZone() {
    let toronto = TimeZone(identifier: "America/Toronto")!
    let london = TimeZone(identifier: "Europe/London")!
    let sent = 1_795_408_200_000.0
    let now = Date(timeIntervalSince1970: (sent + 3_600_000) / 1000)
    #expect(Format.time(sent, in: london, now: now).hasPrefix("Today"))
    #expect(!Format.time(sent, in: toronto, now: now).hasPrefix("Today"))
    #expect(Format.readTime(sent, in: london, now: now) != Format.readTime(sent, in: toronto, now: now))
  }

  @Test func hours() {
    #expect(Format.hours(0) == "0m")
    #expect(Format.hours(45) == "45m")
    #expect(Format.hours(60) == "1h")
    #expect(Format.hours(845) == "14h")
  }

  @Test func statsLine() {
    let presence = Presence(
      status: "online", stats: Stats(today: 1_200_000, week: 8_400_000, minutes: 840, days: 9), at: 0)
    #expect(Format.stats(presence) == "1.2M · 8.4M wk · 14h · 9/14d")
    // Only what they share.
    let some = Presence(status: "online", stats: Stats(minutes: 30), at: 0)
    #expect(Format.stats(some) == "30m")
    #expect(Format.stats(Presence(status: "online", at: 0)) == "")
  }

  @Test func whatTheyAreDoing() {
    let tool = Activity(tool: "claude-code", project: Project(visibility: "public", repo: "maya/tidepool-ui"))
    #expect(Format.what(Presence(status: "online", activity: tool, at: 0)) == "Claude Code · maya/tidepool-ui")
    let hidden = Activity(tool: "codex", project: Project(visibility: "private"))
    #expect(Format.what(Presence(status: "idle", activity: hidden, at: 0)) == "idle · Codex · private project")
    #expect(Format.what(Presence(status: "online", at: 0)) == "online")
    #expect(Format.what(Presence(status: "offline", activity: tool, at: 0)) == "offline")
  }

  @Test func turnAndAgents() {
    var editing = Activity(tool: "claude-code", state: "working", work: "edit", agents: 3)
    #expect(Format.what(Presence(status: "online", activity: editing, at: 0)) == "editing · Claude Code")
    #expect(Format.detail(Presence(status: "online", activity: editing, at: 0)) == "3 agents")
    // Idle wins, and a kind of work from a newer margind still reads as working.
    #expect(Format.what(Presence(status: "idle", activity: editing, at: 0)) == "idle · Claude Code")
    editing.work = "juggling"
    #expect(Format.what(Presence(status: "online", activity: editing, at: 0)) == "working · Claude Code")
    let approval = Activity(tool: "codex", state: "approval", work: "run")
    #expect(Format.what(Presence(status: "online", activity: approval, at: 0)) == "needs approval · Codex")
    let waiting = Activity(tool: "codex", state: "waiting")
    #expect(Format.what(Presence(status: "online", activity: waiting, at: 0)) == "waiting for you · Codex")
  }

  @Test func otherSessions() {
    let front = Activity(tool: "claude-code", state: "working", work: "edit")
    let presence = Presence(
      status: "online", activity: front, others: [Activity(tool: "codex"), Activity(tool: "claude-code")], at: 0)
    #expect(Format.what(presence) == "editing · Claude Code · +2 more")
    #expect(String(Format.whatText(presence, more: false).characters) == "editing · Claude Code")
  }

  @Test func groupLines() {
    let name: (String) -> String = { ["maya": "Maya", "sam": "Sam", "kai": "Kai"][$0] ?? $0 }
    func line(_ e: GroupEvent) -> String { Format.event(e, me: "me", name: name) }
    #expect(line(GroupEvent(t: "created", by: "maya")) == "Maya made the group")
    #expect(line(GroupEvent(t: "created", by: "me")) == "You made the group")
    #expect(line(GroupEvent(t: "added", by: "maya", who: ["sam", "kai"])) == "Maya added Sam and Kai")
    #expect(line(GroupEvent(t: "added", by: "maya", who: ["me"])) == "Maya added you")
    #expect(line(GroupEvent(t: "added", by: "me", who: ["sam"])) == "You added Sam")
    #expect(line(GroupEvent(t: "removed", by: "maya", who: ["me"])) == "Maya removed you")
    #expect(line(GroupEvent(t: "removed", who: ["me"])) == "You were removed")
    #expect(line(GroupEvent(t: "left", by: "kai")) == "Kai left")
    #expect(line(GroupEvent(t: "renamed", by: "maya", name: "Weekend hack")) == "Maya renamed the group Weekend hack")
    let text = ChatMessage(id: "1", peer: "g:x", direction: "in", text: "hi\nthere", sentAt: 0, from: "maya")
    #expect(Format.groupPreview(text, me: "me", name: name) == "Maya: hi there")
    let mine = ChatMessage(id: "2", peer: "g:x", direction: "out", text: "ok", sentAt: 0)
    #expect(Format.groupPreview(mine, me: "me", name: name) == "You: ok")
  }

  @Test func publicRepoLinksToGitHub() {
    let open = Activity(tool: "claude-code", project: Project(visibility: "public", repo: "maya/tidepool-ui"))
    let text = Format.whatText(Presence(status: "online", activity: open, at: 0))
    #expect(text.runs.compactMap(\.link) == [URL(string: "https://github.com/maya/tidepool-ui")!])
    let closed = Activity(tool: "codex", project: Project(visibility: "private"))
    #expect(Format.whatText(Presence(status: "online", activity: closed, at: 0)).runs.compactMap(\.link).isEmpty)
    #expect(Format.githubURL("evil.com/x?y") == nil)
    #expect(Format.githubURL("../x") == nil)
    #expect(Format.githubURL("maya/tidepool-ui")?.absoluteString == "https://github.com/maya/tidepool-ui")
  }
}
