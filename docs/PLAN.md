# Margin — rebuild plan

Agreed 2026-11-21. Replaces the prototype, archived at `~/Developer/TerminalText` (commits `f9b0121`, `15b36b7`). What we learned building it is in [KNOWLEDGE.md](KNOWLEDGE.md); the agreed UI is in [DESIGN.md](DESIGN.md). This plan reuses those findings but none of the prototype code by default.

The rebuild runs in **phases**. Each phase ends with a review, and the next starts only when the owner agrees.

## 1. Product

**One line:** see what your friends are building, from one spot at the edge of your screen.

**For:** developers who work in terminals and AI coding tools (Claude Code, Codex, OpenCode, Gemini CLI, Cursor and others), on macOS first.

**Core loop:**
1. You work as usual. Margin's strip at the screen edge shows which friends are coding.
2. Open it to see what they're working on, chat, or add friends.
3. Your all-time token total sits in your header and on your row for friends (replaces XP).

**v1 includes**
- One home: the **screen-edge drawer** described in DESIGN.md (collapsed strip of dots + unread; expanded Friends / Add / Settings; chat inside the drawer; first-launch flow).
- Sign in with GitHub; invite-only friends (requests, accept, decline, remove, block, report).
- Live presence from Claude Code, Codex, OpenCode, Gemini CLI, Qwen Code, Factory, CodeBuddy, Qoder, Kimi Code, Cursor (its agent hooks, not an editor surface), Ollama and LM Studio (presence only) and the shell, with privacy controls (invisible, per-field, close friends, per-repo overrides).
- What a friend's agent is doing in Claude Code (owner's call 2026-11-30): working, waiting for you or needing approval; the kind of work (reading, editing, running commands, the web, the browser through Claude in Chrome, agents); subagents running. Other tools follow once their hooks are checked (KNOWLEDGE.md §3).
- Group chat (owner's call 2026-11-30, DESIGN.md Group chat): any of your friends, up to 16, everyone equal, encrypted to each member over the 1:1 sessions. Built 2026-11-30; the two-Mac check (TESTING.md) is still to do.
- What you're listening to (owner's call 2026-12-02, DESIGN.md Friends tab): the song playing in Spotify or Music on your Mac, on your row and profile, a Spotify track as a link; read from the apps' own announcements, with no sign-in, permission or Spotify API.
- End-to-end encrypted 1:1 chat with offline delivery and safety-number verification.
- Connecting tools from the drawer's settings (installs/removes hooks with consent and backups); account export and deletion; privacy policy.
- Token totals (input + output + cache writes, all connected tools) in the header and on every friend; theme setting (System/Light/Dark + accent). No XP or levels.
- Stats on every online friend's card: tokens today and this week, time in a tool this week, active days of the last 14 (DESIGN.md, Friends tab). No rankings or streaks.
- Profiles for friends and yourself: this week's tokens, prompts and time, tokens over 14 days, today and all-time totals, sessions, longest session, main tool and model, with GitHub pictures (DESIGN.md, Profile).

**In v1 since 2026-12-07 (owner):** Global, one public room for everyone on Margin (DESIGN.md, Global tab).

**In v1 since 2026-12-11 (owner):** reactions on messages in chats, groups and Global (DESIGN.md, Chat → Reactions).

**Not in v1:** VS Code and Cursor as editor surfaces, Antigravity (until its hooks fire reliably), a TUI, the Claude Code status line, other surfaces (the menu bar is a placement of the drawer, not a surface); duels and goals, stuck/help requests, cosmetics, multi-device, Linux/Windows apps, tmux pane, terminal-native notifications, git push hook; GIFs and other attachments (owner's call 2026-11-22: Tenor's API is gone, GIPHY is paid, Klipy must be called from the app, and sending them privately needs encrypted attachments stored on the server).

## 2. Principles

- One home on screen: the drawer. No other surface without the owner's agreement.
- Friends only ever see what you'd post publicly. Privacy is enforced locally, never trusted to the server.
- Plain and fast first; style after the behaviour feels right.
- Agree the design of a feature before building it; every phase ends with tests, docs and a demo.

## 3. Architecture

```
reporters (tool hooks, OpenCode plugin, shell, local model polling) ─▶ margind ─▶ api server ─▶ friend's margind ─▶ friend's drawer
                                                                   ▲
                                              Margin.app (drawer) ─┘ local socket
```

- **Margin.app** — the drawer (Swift/SwiftUI, Xcode project). The only UI.
- **`margind`** — background service: sessions, redaction, encrypted local store, Signal sessions, outbox, settings. The only thing that talks to the server. A separate Bun process (decided at Phase 2 kickoff), reusing KNOWLEDGE.md's findings and libsignal JS.
- **`api`** — Bun HTTP + WebSocket service: auth, friend graph, key directory, presence fan-out (memory), ciphertext queue. Postgres.
- **Protocols** — local (app/reporters ↔ margind) and server (margind ↔ api), versioned and validated against shared schemas at every boundary.

### Tech choices
- TypeScript on Bun 1.3.x for margind and api; **Biome** for lint + format; strict tsconfig; **Valibot** schemas shared by every TypeScript component.
- Postgres 17 (Neon) with versioned migrations; SQLite + AES-GCM locally, key in the Keychain.
- `libsignal` for X3DH + Double Ratchet.
- Margin.app in Swift/SwiftUI with Xcode (proper SwiftUI, signing, notarization, auto-update).

## 4. Phases

### Step 0 — Clean machine ✓ (2026-11-21)
Prototype servers stopped; its hooks, links and status-line lines removed with backups; data and Postgres volume kept for reference.

### Phase 1 — Design ✓ (2026-11-21)
Where Margin lives and how it behaves: [DESIGN.md](DESIGN.md), with a visual mockup at https://claude.ai/artifact/EFDoG2nu21M53kM8xAhuYr. Signed off by the owner on 2026-11-21, on condition that themes changing fonts and colours come after Phase 2.

### Phase 2 — Functionality ✓ (2026-11-22)
Build the core against DESIGN.md and prove it **between two different users on two different machines**, each with their own margind, through a staging server that runs on neither machine (Fly.io + Neon).

Kickoff decisions (2026-11-21):
- **margind is a separate Bun process**; Margin.app is a thin Swift UI over a local socket.
- **Second machine:** a friend of the owner's has offered their Mac for the two-machine tests (a macOS VM on this Mac is the fallback).
- **Xcode** is installed by the owner in parallel; everything up to step 6 doesn't need it.

Build order:
1. ✓ Bootstrap: Bun workspaces (`packages/protocol`, `apps/api`, `apps/margind`), Biome, strict tsconfig, CI.
2. ✓ Protocol: Valibot schemas for server and local messages, with the protocol version.
3. ✓ api: GitHub device sign-in, friends, key directory, presence fan-out, ciphertext queue; Postgres + SQLite.
4. ✓ margind: encrypted store, Signal sessions, transport, tool hooks, token totals, redaction.
5. ✓ Two-daemon end-to-end tests on one machine (`apps/margind/test/e2e.test.ts`).
6. ✓ Margin.app: the drawer, built against the mockup (`apps/mac`, a Swift package; `bun run dev` runs it locally with simulated friends).
7. ✓ Server on Fly.io + Neon (live at https://margin-api.fly.dev), real GitHub sign-in, self-contained Margin.app with automatic updates (Sparkle, served by the server); run the matrix between this Mac and the friend's Mac; record in `docs/TESTING.md`.

Scope: sign-in, friends, presence from each v1 tool, token totals, privacy settings, chat, the drawer (collapsed, expanded, chat, Add, Settings incl. five themes with light and dark plus accent, first launch, connecting tools). Every colour, font, size and shape comes from one theme definition.

Test matrix — each row run on both machines, in both directions:

| Area | Must pass |
|---|---|
| Sign-in | GitHub sign-in from the drawer; sign out and back in |
| Friends | Request, accept, decline, remove; mutual request auto-accepts; block makes the blocker indistinguishable from an unknown handle |
| Presence | Activity from each connected tool (Claude Code, Codex, OpenCode, Gemini CLI, Qwen Code, Factory, CodeBuddy, Qoder, Kimi Code, Cursor, Ollama, LM Studio, shell) shows up on the other machine within 5 s; sessions end when the tool exits or goes idle |
| Privacy | Invisible, hidden fields, close friends and repo overrides take effect on the other machine |
| Chat | Both directions; delivered after the receiver was offline; history survives app and daemon restarts; forged sender rejected |
| Tokens | Each machine's total matches its tools' own usage records; the friend sees the same number within 5 s; hidden when the tokens field is off |
| Drawer | Collapsed dots and unread match reality; every expand trigger works and can be switched off; never steals focus unless typing |
| Tools | Connecting/disconnecting each tool from Settings installs/removes only Margin's hook, with a backup |
| Versions | An older app gets an "Update Margin" state, not a crash |
| Leaks | No path, branch, file name, prompt or private repo name leaves either machine (leak harness + server inspection) |

Results are recorded in `docs/TESTING.md`. **Done when** every row passes. Every row passed on two Macs, both ways, on 2026-11-22 (Margin 0.1.82).

### Review
What worked, what felt wrong, and what comes next, then production (signed app, Homebrew, monitoring, backups) and a private beta. Crash and error reports already reach the server (DESIGN.md, Settings → Crash reports); read them with `bun run crashes [days]`.

## 5. Engineering practices

- `main` is always releasable; short-lived branches with PRs; squash merges with "why"-focused messages; commits authored as `183426759+aplaino@users.noreply.github.com`.
- Tests: unit per package; daemon ↔ api integration on SQLite in memory and Postgres; end-to-end with two daemons; two-machine runs for Phase 2. The drawer's look and feel is checked by the owner (no screen automation).
- Every external input validated (protocol schemas, handles, text scrubbing, server values used in paths); security review at the end of Phase 2.
- Semantic versioning for the app and margind; protocol version bumped on breaking changes.

## 6. Hosting and distribution

- **Fly.io** (api) + **Neon** (Postgres) — decided.
- **Open source** under AGPL-3.0-or-later (owner's call, 2026-11-22): the repo is public, the bundled libsignal-node is GPL-3.0, and AGPL also keeps modified servers open.
- Signed, notarized direct download + Homebrew; not the Mac App Store (Margin installs hooks into other tools' config files).
- Apple Developer Program before the beta (ad-hoc signed builds until then). Waiting on it for macOS notifications: the friend's GitHub picture in place of Margin's icon, as Messages shows senders. That's a Communication Notification (an `INSendMessageIntent` donated with each message), which needs the `com.apple.developer.usernotifications.communication` entitlement and a provisioning profile, and an ad-hoc signature can't carry either. It would also let Focus allow chosen friends through. The one way to show a picture today is an image attachment, a thumbnail on the right of the banner, where macOS puts sent images; left out so a notification never looks like a friend sent a photo (owner's call, 2026-11-22).
- **Open:** domain (`margin.dev`, `getmargin.app`, `usemargin.dev` — check availability).

## 7. Risks

| Risk | Mitigation |
|---|---|
| Tool hook payloads change between versions | Version-pinned adapters with payload fixtures in tests; degrade to tool-only presence |
| The drawer collides with the Dock, hot corners or window edges | Edge and vertical position settings; Dock-aware default; click-through outside the strip (DESIGN.md §2–3) |
| Presence metadata visible to the server | Documented; minimal fields; memory only |
| Scope creep | v1 list is fixed; everything else goes through "Not in v1" and the owner |
