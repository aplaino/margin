# Margin — design (v1)

Agreed with the owner on 2026-11-21 (Phase 1). This is the source of truth for what Margin looks like and how it behaves. Anything not described here is out of scope for v1; propose changes to the owner before building them.

## 1. Purpose

Margin shows what your friends are building, from one fixed spot at the edge of your screen, without getting in the way of your own work. Glance at it to see who's coding and in what; open it to see details, chat, add friends or change settings.

**One home.** Margin is a single drawer, at a screen edge or under its menu bar item. It never follows windows (the prototype's window-docking felt glitchy) and draws nothing inside terminals or editors. Terminals and AI tools are activity sources only.

## 2. Placement

- **Moving it: drag the strip.** Drag along the edge to put it at any height; drag it across the screen and it switches to the other edge as the pointer crosses the middle, settling on the side you let go. A press that moves less than 3 px is a click. The cursor shows a closed hand while dragging, and hover-to-open waits until you let go.
- **Edge:** right by default.
- **Vertical position:** saved as a fraction of the screen height, so it holds across displays and resolutions. Until you move it: the middle, except when the Dock sits on the same edge, then near the top, so hovering Margin never reveals the Dock. (The owner's Dock auto-hides on the right, vertically centred.) Settings has **Reset position**.
- **Opening:** the drawer opens downward from a strip in the top half of the screen and upward from one in the bottom half.
- **Range:** the strip can sit anywhere from just under the menu bar to the bottom of the screen (above the Dock when it's on that edge and not hidden). Parking it in a corner can put it next to a hot corner; that's your call.
- **Display:** the screen that contains the frontmost window (falling back to the one with the pointer). It moves to another display only when you switch work there, never while open.
- **Full-screen apps and Spaces:** visible on every Space and over full-screen apps, unless Settings → Position → **Hide in full-screen apps** is on (off by default; issue #6): then the strip and the message tab go while the strip's display shows a full-screen app (read from the window server's current desktop for that display, so another display keeps its strip), and come back when you leave it. Messages still arrive and count as unread, and ⌥M still opens the drawer over the app. Games that take the display without a full-screen desktop aren't detected.
- **Corner (owner's request, issue #7, 2026-11-24):** Settings → Position → **Screen edge | Corner | Menu bar**. In a corner the strip tucks into the one chosen from a small picture of the four (it starts at the top of the side it was on), opens toward the middle (down from a top corner, up from a bottom one), and settles into the nearest corner when dragged. **New messages: Peek out** (default) slides the tab out as on the edge; **Stay in the corner** leaves it to the strip's glow. Where the Dock or menu bar don't already keep it from the screen's very corner, it stays 6 pt clear, so a macOS Hot Corner there still fires on its own. One corner for whichever display Margin is on; not per display.
- **Stage Manager:** sits above the stage; unaffected.
- **Menu bar (agreed with the owner 2026-11-21, at a user's request):** Settings → Position → **Screen edge | Menu bar**; one or the other, never both. In the menu bar, Margin is a menu bar item, which macOS places beside the notch on the right (or at the right of a menu bar without one); ⌘-drag moves it. The left of the notch is the active app's menus, where macOS reserves nothing, so Margin doesn't go there. The item shows up to 6 dots (● in a tool, ◐ idle), then `+N`, then the unread badge; a dim dot when nobody's online, a hollow one when signed out. Hover, click and ⌥M open the drawer, which slides down from under the menu bar with its top corners square; the new-message tab slides down under the item. When macOS tucks the item under the notch because the menu bar is full, the edge strip appears after 2 s until there's room, and Settings says why. When the whole menu bar is hidden (a full-screen app, or a menu bar set to hide), Margin hides with it and comes back with it; no strip appears (owner's call, 2026-11-21).

## 3. Collapsed state (always visible)

```
  screen edge ─▶ │
                 ▐   ← top of strip
                 ●   in a tool (Claude Code, Codex, Cursor, a local model, shell…)
                 ●
                 ●
                 ◐   idle (online, no recent activity)
                 ·
                 2   unread messages
                 ▐   ← bottom of strip
```

- A slim, translucent strip about **8 px wide**, flush with the screen edge, only as tall as its content. Minimum height 32 px.
- **One dot per online friend**: solid ● in a tool, ◐ idle. Offline friends aren't shown. Order: in a tool, then idle, each by most recent change.
- More than 12 online friends: the first 12 dots, then `+N`.
- **Unread count** below the dots when above zero.
- **New message:** the unread count becomes a filled badge until read, on the strip and the menu bar item, whichever alerts you've chosen: it's status, not an alert. Then one kind of alert, never both (agreed with the owner 2026-11-22), chosen in Settings → Notifications:
  - **Margin** (default): the strip pulses five times and a tab slides out beside it for about 8 seconds, two lines with an edge in the unread colour: the sender, then the first words ("Maya" / "want to pair…", or "New message" with **Name only**). Hovering keeps the tab out; clicking it opens the chat. (Made larger, longer and brighter by the owner 2026-12-17: the 4-second one-line tab was easy to miss.) **Show** chooses **Preview** (default, the owner's choice), **Name only**, or **Glow only** (the pulse, no tab); the preview option notes that anyone looking at the screen can read it.
  - **macOS**: a macOS notification instead, with a sound, and no pulse or tab. The title is the friend's name; the subtitle is what they're doing, only as they share it with you and only while they're in a tool ("Claude Code · maya/tidepool-ui"); the body is the message (up to 300 characters) with **Preview**, or "New message" with **Name only**. Each friend is one thread in Notification Center. Clicking opens the drawer on that chat; **Reply** sends from the notification the way the chat field does (and waits for margind if the click is what opened Margin) and marks the chat read; **Mark as Read** does that alone. Banners show even while Margin is the active app, unless that chat is open. A friend's notifications leave Notification Center once the chat is read (opened in the drawer, Reply or Mark as Read), and a message's goes when it's unsent or deleted. With **Preview** a line says that previews leave Margin's encrypted store: macOS can show them on the lock screen and keeps them in Notification Center. Choosing macOS asks for permission to show alerts and play sounds; while macOS doesn't allow them (denied, turned off, or alert style None in System Settings), the page says so with **Open System Settings**, and Margin uses its own alerts with the same **Show** choice until it does. No GitHub picture yet: see PLAN.md §6.
  - Bursts: Margin's own alerts pulse once in 30 seconds per friend; each later message in that time updates the tab with its words and keeps it out another 8 seconds, without pulsing again (owner's call 2026-12-17: a quick run of messages showed only the first and the rest went unseen). macOS notifications show every message, as Messages does, so the thread holds the whole conversation, but only the first in 30 seconds plays a sound (changed by the owner 2026-11-22: a friend's quick run of messages showed one banner and dropped the rest). Focus mutes them like any app's, including macOS's own rule for when the display is mirrored or shared (System Settings → Focus → Do Not Disturb); they still reach Notification Center.
  - **Friends coming online (issue #9, 2026-11-24):** Settings → Notifications → **Off** (default) | **Close friends** | **Everyone**. A quieter tab where a message's would be: the friend's dot, "Maya is online" and what they're doing if they share it (only with **Show: Preview**; none at all on **Glow only**), gone after 3.5 s (hovering keeps it); clicking opens their chat. Arrivals within 3 seconds share one ("Maya and Sam are online", "Maya, Sam and 3 more are online", which opens Friends). Never for someone back within 15 minutes, at most once an hour per friend, at most three a minute, nobody for a minute after Margin starts, reconnects or the Mac wakes, not while alerts are paused, the drawer is open or the strip is hidden over a full-screen app; a message always takes the tab's place.
  - **Emoji (owner, 2026-12-08):** a smiley beside the message field (in chats, groups and Global) opens a grid of Apple's emoji (about 1,300; more added 2026-12-08): Smileys, People, Animals & Nature, Food & Drink, Activities, Travel & Places, Objects, Symbols and Flags, with your last eight under Recent. A row of each group's emoji across the top jumps to it, and a search field finds emoji by the names macOS gives them ("rocket", "thumbs up"). Clicking one adds it to the end of your message and keeps the picker open for more. It's Margin's own popover, not macOS's Character Viewer, which runs as another app and would close the drawer when clicked.
- **Nudges (issue #8, 2026-11-24; more and very large ones 2026-12-02):** the wave beside a chat's message field (or typing `/nudge`) sends one. Holding the wave down sends a **very large nudge**: the wave grows as you hold, turns the accent colour after 0.6 s, and sends when you let go (letting go outside it sends nothing; `/nudge!` and a VoiceOver action send one too). A nudge is an ordinary end-to-end encrypted message whose text is two invisible separators and 👋 (three for a very large one), so an older Margin shows 👋 and nothing typed can pass for one; it counts as unread and both chats show a line ("Maya sent you a nudge", "You sent a very large nudge"; "sent you a nudge" in the tab and notification). Every nudge shakes the friend's open drawer side to side, or their strip along its edge (a glow instead in the menu bar or with Reduce Motion, nothing while the strip is hidden over a full-screen app), not while alerts are paused, and not with Settings → Notifications → Nudges on **Quiet** (default **Shake**). A very large one shakes about three times as far for twice as long, and its tab shows even in a burst of messages. Only Margin's own windows move: macOS gives apps no way to shake the screen. Limits hold whoever sends: your margind sends at most one nudge to each friend every 10 s ("You can't send a nudge that often") and a very large one every 2 minutes; theirs keeps at most one from each friend every 8 s, and a very large one sooner than 110 s after the last shows as a nudge. Not yet: muting nudges from one friend, and a sound.
  - Either way, there's no alert while you're reading that chat, and Settings → Notifications → **Pause alerts** (off, for 1 hour, or until 8 AM) silences both for that long; messages still arrive and count as unread. Margin's own alerts aren't macOS notifications, so Focus doesn't silence them; Pause alerts does. Someone who had the old **macOS notifications** switch on moves to **macOS** with **Name only**, which is what their notifications showed before.
- **Nobody online, nothing unread:** the strip fades to a faint hairline (3 px, 25% opacity) at the screen edge, so there's no dark notch when there's nothing to see. It stays in place and still opens on hover or click; it comes back to full strength while the pointer is on it and as soon as a friend comes online or a message arrives. It fades only while hover-to-open is on: with hover off the strip has to be seen to be clicked, so it stays at full strength (the owner lost it at the top of the right edge, faded, with hover off). On by default; Settings → Position → **Fade the strip when nobody's online** turns it off.
- **Not signed in / daemon not running:** a single hollow ○ dot; expanding shows what to do.
- **Click-through:** only the strip's own pixels take the pointer. Anything outside it, such as a window's scroll bar or resize edge, behaves as if Margin weren't there.
- Colours follow light/dark mode; the strip is translucent so the window behind stays visible at the edges.

## 4. Expanding and collapsing

| Trigger | Default | Behaviour |
|---|---|---|
| Hover | On | Pointer rests on the strip for 250 ms (intent delay, so passing over doesn't open it) |
| Click | On | Click the strip |
| Hotkey | On, ⌥M | Toggles open/closed from anywhere |

Each trigger is switchable in settings, and the hotkey can be changed.

**Collapses when:** the pointer leaves the expanded panel for 400 ms (only if it was opened by hover), you press Esc, you press the hotkey again, or you click outside it. **Never** while you're typing in a field.

**Animation:** slides out from the edge in 150 ms; with Reduce Motion on, it fades instead.

**Focus:** opening Margin doesn't take keyboard focus from your work. It takes focus when you click into it, click its menu bar item (as any menu would), or open it with the hotkey; hovering or clicking the edge strip doesn't. Esc returns focus to the app you were in.

**Keyboard (when the drawer has focus — opened with ⌥M or from the menu bar item, or once you click into it):** ↑/↓ move through friends or chats (the selected row is outlined in the accent colour and scrolled into view), Return does what a click does (a friend's profile on Friends, the chat with the message field ready on Chats; on a profile, Return opens the chat), Tab/⇧Tab step through Friends, Chats, Global (when shown), Add and Settings, ⌘1–⌘5 jump to them (⌘1–⌘4 with Global hidden), ⌘F searches chats and ⌘N starts a new one (↑/↓ and Return work from those fields too), Esc goes back one level (chat → list → collapsed; on Chats, New Chat or a search is left first). On Add and Settings, ↑/↓ outline each control in turn, Space or Return toggles or presses it (or puts you in a text field), and ←/→ change a choice (appearance, theme, accent, new-message alert); Esc leaves a text field. While typing in a field, keys stay with the field. Outlines show only while you move with the keyboard, like focus rings: moving the pointer, clicking or scrolling in the drawer hides them (the mouse gets the hover highlight), and the next arrow press shows the outline where you were before moving on (owner's call 2026-11-22).

## 5. Expanded panel

About **260 px** wide, as tall as needed up to 70 % of the screen height, anchored at the strip's vertical position. Translucent, rounded inner corners, native system font.

### Header and tabs (reworked with the owner 2026-12-08: nothing cut off, one way to your profile)
```
┌──────────────────────────────┐
│ (AP) 118.7M tokens         › │  ← you: picture and dot, all-time total, @handle;
│      @aplaino                │    one button, opens your profile
│  👥    💬²   🌐    👤¹   ⚙   │  ← five equal tabs: a symbol over its label; counts
│ Friends Chats Global Add Set…│    are badges on the symbol (² unread, ¹ requests)
├──────────────────────────────┤
```
- The selected tab is in the accent colour on a light tint, its symbol filled. A label too long for its fifth of the width shrinks a little rather than ending in "…"; counts are never part of the label, so they're never cut off (over 99 shows "99+").
- Opening the drawer with unread messages while on Friends or Global shows Chats, so the count in the menu bar or strip leads straight to the chat.
- Names and chat previews take a second line rather than ending in "…".
Margin starts on **Chats** (owner's call, 2026-11-24: it's what you come back to while texting back and forth); right after first-launch setup it shows **Friends**, to find people.

**Tokens** replace XP. Each person's number is their all-time total of input, output and cache-write tokens across Claude Code, Codex and OpenCode; cache reads are excluded because they repeat the same context on every turn and would swamp the number. Shown as 2.4M / 48.1M (one decimal). It's read locally from each tool's own usage records (Claude Code transcripts carry per-message `usage`; Codex and OpenCode sources to be confirmed in Phase 2) and only the total is sent. Your own total heads the drawer, rolling up as tokens come in. Settings → General → **Token total** picks its unit (Millions by default; Exact, Auto, Thousands, Billions, Trillions, Lakh, Crore), one of 29 notations from the game Antimatter Dimensions and its community (Engineering, Letters, Emoji, Logarithm, Brackets, Infinity, Roman, Dots, Zalgo, Hex, Imperial, Clock, Prime, Shi, Blind, All; Greek Letters, Omega, Japanese, Chinese, Elemental, Binary, Hexadecimal, English, Flags, Yes/No, Emojier, Tritetrated, Precise Prime; ported from its MIT-licensed library in `Notations.swift`), or **Scientific notation** (1.19 × 10⁸); anything but the default drops the word "tokens", and a number too long for the line wraps; it's also in Settings → Account, on every friend's row, in the chat header and on offline friends. You can hide it from friends under Privacy → Friends see → tokens. Your picture, total and handle at the top are one button to your profile.

### Friends tab
Laid out like an activity card (structure from Discord's, owner's call 2026-12-06; in Margin's own themes):
```
│ (MC) Maya Chen         48.1M │  picture with the presence dot on its corner
│   editing · maya/tidepool 47m│  where the turn is · project (a link) · how long
│   Claude Code · claude-opus-5-5 · 2 agents · +1 open
│   ♪ Midnight City — M83      │
│   ▁▃▁▅▇▂▁▃▆█▄▂▅▇ 1.2M today 2× usual   last 14 days, today in the accent colour
│ (LP) Leo Park          21.7M │
│   needs approval · 🔒School 1m│  a private project they named
│   Codex · gpt-6.1-sol        │
│ (KT) Kai Tanaka         9.3M │
│   waiting on Kai · kai/notes 3m
│ (AR) Ana Ruiz           112M │
│   online · 4 sessions open   │  nothing happening in any of them
│ (SR) Sam Rivera        12.9M │
│   idle · OpenCode · glyphs   │
│ OFFLINE                      │
│ ○ Jules Martin  6.8M · 4h ago│
│ ──────────────────────────── │
│ ♪ Friends see: Dreams — Fleetwood Mac   your own song, while it's shared
└──────────────────────────────┘
```
- Online first (in a tool, then idle), then offline in one line each with "last seen".
- What they're doing wraps onto more lines rather than being cut off.
- **What their agent is doing (agreed with the owner 2026-11-30; names and "open" 2026-12-06):** the line starts with where its turn is: **working**, or the kind of work while it's working (**reading**, **editing**, **running commands**, **on the web**, **in the browser** for Claude in Chrome, **running agents**), **needs approval** (in the idle colour) while it's asking to use a tool, and **waiting on Kai** once the turn is done (it's waiting on them, not you; your own reads **waiting for you**). After 5 minutes of waiting, or before its first prompt, a session is just **open**: it no longer comes first, and when every session is open the line reads "online · 4 sessions open". The time at the end is the session's length while working and how long it has waited or asked otherwise. Under it: tool · model · "2 agents" while subagents run · "+1 open" for their other sessions. A turn whose subagents work on in the background stays working until the last one ends. Idle wins over all of it. Only the tool's name is read to tell the kind of work, never what it was given. Each follows its own Privacy → Friends see switch (**Working or waiting**, **Kind of work**, **Subagents**, on by default). Claude Code only for now; other tools join once their hooks are checked.
- **What they're listening to (agreed with the owner 2026-12-02; settings 2026-12-06):** while a song plays in Spotify or Music on their Mac, a line under what they're doing reads "♪ Midnight City — M83", also in their profile's Now group. A Spotify track is a link to `open.spotify.com/track/<id>`, built on your Mac from the track's id alone (22 letters and digits); Music tracks and Spotify podcasts and local files aren't links. It shows while idle too, never while offline or invisible. Margin listens for the notification each app posts on a track change, pause or stop, so it asks no permission, never launches either app and never contacts Spotify; it learns the song from the next change after Margin starts, and pausing, stopping or quitting the app clears it. Spotify ads are never shown. Privacy & Security → **Music**: **Share what you're listening to** (on by default), then **From Spotify** and **From Music**, and a box showing exactly what friends see right now. It goes wherever your activity goes (with close friends only, only they see it). So sharing is never a surprise, the foot of Friends reads "Friends see: Dreams — Fleetwood Mac" while a song is shared; clicking it opens Privacy & Security (there's no quick Hide: the setting is the switch, owner's call). Music on your phone or another device doesn't show.
- **Several projects at once (agreed with the owner 2026-11-30):** the row shows one session and "+2 open" for their other coding sessions; their profile's Now group lists each of them. The one shown is a session asking for approval if there is one, then one working, then one waiting, then an open one; the coding tool they last prompted among equals. A session in a repo they've hidden is left out entirely (not shown, not counted), so their next session shows instead of only "online". Each other session follows the same Friends see switches; a terminal or local model beside them isn't counted.
- **Private project names (owner, 2026-12-06):** Privacy & Security → **Project names** lists the private projects you have open (and any you've named), by repo or folder name, each with a field for the name friends see instead of "private project", with a lock before it ("🔒 School"). It's kept by GitHub repo, or without one by the folder holding `.git` (or the folder itself), and only the name is sent. Empty means "private project" again. A name is letters, marks and digits in any script, spaces and a little plain punctuation (' & + ( ) - _ , ! ?), so no slash, dot or look-alike can make it pass for an owner/repo or fake another part of the line; anything else typed becomes a space. How long a turn has waited or asked follows the **time** switch as well as **Working or waiting**.
- **A public repo is a link (owner's call 2026-11-30):** its owner/name on the row and in the profile opens it on GitHub in the browser; anywhere else on the row still opens the profile. Built only from a name that passed the repo check, so it can only lead to github.com; private projects are never links.
- **The last 14 days at a glance (owner, 2026-12-06; replaces the stats line):** tiny bars of tokens on each of the last 14 days, today in the accent colour and a day off as a flat line, then tokens today and, once today has caught up with their usual day, "a usual day" or "2× usual" (owner, 2026-12-06: usual is the median of their earlier days with any use, at least 3 of them; a day that is quiet so far says nothing, since it isn't over). Worked out on your Mac from the 14 numbers they already send; days follow the sender's local midnight. The token numbers follow Privacy → Friends see → **tokens**; with close friends only, everyone else gets them like the total. The rest is on their profile. No rankings, streaks or comparisons between friends.
- Click a friend (online or offline), or press Return on them, to open their profile.
- Unread messages show only on Chats (its rows and the count on the Chats tab), never on Friends; opening a chat from the message tab beside the strip leaves Chats underneath, so Back goes there (owner's call 2026-11-22).
- Empty states: "No friends yet — Add someone by their GitHub handle" (with the Add tab highlighted); "Nobody's online right now".

### Profile (agreed with the owner 2026-11-22; Now and comparisons 2026-12-06)
```
┌──────────────────────────────┐
│ ‹                            │
│  (◉)  Maya Chen              │  GitHub picture with the presence dot
│       @maya-chen · online    │
│ NOW                          │
│ ╭────────────────────────────╮
│ │ ▣ editing             1h 12m  every open session, the first in front
│ │   maya/tidepool-ui         │
│ │   Claude Code · opus · 3 agents
│ │ ▣ waiting on Maya       2m │
│ │   🔒 Client app · Codex     │
│ │ ♪ Midnight City — M83      │
│ ╰────────────────────────────╯
│ THIS WEEK                    │
│ ╭──────╮╭──────╮╭──────╮     │
│ │ 6.1M ││ 312  ││ 14h  │     │
│ │tokens││prompt││in tools    │
│ │2× last│45 a day│2h a day   │
│ ╰──────╯╰──────╯╰──────╯     │
│ LAST 14 DAYS     average 660K│
│  ▁▃▁▅▇▂▁▃▆█▄▂▅▇  - - - - - - │  dashed line at their average
│  M T W T F S S M T W T F S S │  today in bold
│ Active 12 of the last 14 days · 1.2M today · 2× usual
│ HOW THEY WORK                │  Mostly in, Model, Sessions this week, Longest
│                              │  session, Prompts today, Prompts and Tokens all time
└──────────────────────────────┘
```
- Opened by clicking a friend on the Friends tab, or their name in the chat header; Esc or ‹ goes back (from a chat opened here, back to the profile). At the foot, **Message** (opens the chat; Return does too) and the nudge wave (hold for a very large one), owner's call 2026-12-06. Sections carry a small coloured symbol (Now, Listening, This week, Last 14 days), the session in front is tinted in its state's colour (working in the in-a-tool colour, approval in the idle colour, waiting in the accent), and this week's tokens show in the in-a-tool colour when they're up on the week before.
- Clicking yourself at the top of the drawer (picture, token total and @handle, one button that highlights on hover; owner's call 2026-12-08) opens **your** profile, exactly as friends see it: anything switched off under Privacy → Friends see says "Hidden", and while invisible it says friends see you as offline. Return does nothing there.
- Stats laid out like a game's stat sheet, in the app's own look: grouped rows, tabular numbers, no levels, XP, ranks or comparisons between friends. Each number is set against their own past only: this week's tokens against the week before ("2× last week", "+30% vs last week", "same as last week"), prompts and time as a daily average, today against their usual day, the chart against their 14-day average.
- **Prompts** count every prompt sent to a coding tool (from its prompt hook; never the text). Shell commands and local model requests don't count. **Sessions** are coding sessions started; **Longest session** is one session's time in a tool; **Mostly in** and **Model** are the tool and model with the most time this week.
- Each group follows its Privacy → Friends see switch: tokens (today, week, the 14-day chart), **prompts** (a switch of its own, on by default), time (time, active days, sessions, longest), tool and model. With close friends only, everyone else gets the token and prompt numbers, like the token total.
- Time, tool and model aren't counted while you're invisible or in a repo you've hidden, and a model named like one of your folders is never recorded. Counting starts with the update (no history).
- An offline friend's profile keeps their last stats, marked "Stats as of 4h ago".
- The GitHub picture is fetched from github.com by the app and cached; GitHub sees the request (owner's call).

### Chat
```
┌──────────────────────────────┐
│ ‹  Maya Chen                 │
│    Claude Code · tidepool-ui │
├──────────────────────────────┤
│ shipped the new parser!      │
│               nice, how fast │
│               is it now?     │
│ 2x on the big fixtures       │
├──────────────────────────────┤
│ [ Message Maya             ] │
│      End-to-end encrypted    │
└──────────────────────────────┘
```
- Their name opens their profile. Under it: what they're doing, or "offline · last seen 4h ago". Last seen is the last time they were online or idle, kept across restarts; going invisible looks exactly like going offline then, and staying invisible never refreshes it.
- Theirs on the left, yours on the right; history loads when the chat opens.
- **Stretches of conversation (owner's call, 2026-11-24, as in Messages):** a small centred time ("Today 2:14 PM", or the date) above the first message, and again above any message that comes an hour or more after the one before, or on a new day.
- **Staying at the bottom (2026-11-24, issue #3):** opening a chat and sending always bring the newest message and its status fully into view, clear of the fade at the bottom edge. Their new messages, and a status line appearing or changing under yours ("Sending…", "Delivered", "Read"), scroll it down only while you're at (or near) the bottom, never while you've scrolled up to read.
- **Read while open (issue #4):** a chat on screen leaves nothing in it unread: messages arriving in it are read at once, and so are any that came while the drawer was closed on it, as soon as it opens again. "On screen" means you can see it (fixed 2026-12-08, after a report of messages read before they were opened): the drawer is open on that chat with nothing in front of it (setup, the guide, What's New, the theme editor, an error), and if hovering opened it, it has stayed open for a second, so the pointer brushing the strip reads nothing. Only then is its alert held back too.
- Separator times read "Today 2:14 PM", "Yesterday, 9:10 AM", the weekday within the last week ("Monday 9:10 AM"), then the date ("Mon, Nov 9, 9:10 AM"; with the year from another year).
- **Times follow you (owner's call, 2026-11-23):** message times, read times and "Pause alerts until" are in the time zone the Mac is in now, and change while Margin is open when macOS changes it (Date & Time → Set time zone automatically, as you travel). No zone is shown and nothing about your time zone is sent to friends.
- **Read receipts (agreed with the owner 2026-11-22, as Messages does):** under your latest message, while it's the last in the chat, "Delivered" once it's on their Mac, then "Read 2:14 PM" (or "Read Yesterday", or the date) once they've opened the chat. Anything still waiting to leave your Mac says "Sending…". Both travel as encrypted control messages between the two margind, like Undo Send; a read receipt covers that message and everything you sent before it, timed by the server. Settings → Privacy → **Send read receipts** is on by default; turned off, you send none and theirs show as "Delivered". Delivery receipts are always sent, except while you are invisible (they would show your Mac is online); damaged settings turn read receipts off.
- **Not Delivered (agreed with the owner 2026-11-22, as Messages does):** a message the server refuses for any reason other than its rate or queue limits (below), for example because the friend has removed you and your Mac hasn't heard yet, shows a red exclamation circle beside the bubble and "Not Delivered" in red under it, whether or not it's the last in the chat. Clicking the circle offers **Try Again** (sends it again in the same place in the chat) and **Delete…**; right-click also offers Try Again, and Undo Send isn't offered since it never left. In the Chats tab the row shows the same red circle before "You: …". The reason isn't shown, as in Messages; margind logs it with what was refused (a message, a receipt, a preview or an Undo Send), never its text, handle or id. Receipts, previews and Undo Send that are refused fail silently. Removing a friend also marks anything still waiting to go to them Not Delivered.
- Enter sends; Esc goes back to the list. Opening a chat marks it read.
- Copying: right-click a message → Copy, or with the field empty press ↑ to outline your last message, ↑/↓ to pick another, and ⌘C to copy the whole message. ↓ past the last message, Esc, or typing returns to the field. Text inside a message can still be selected with the pointer.
- **Deleting (owner's call 2026-11-22: as Apple's Messages does):** right-click a message → **Delete…** (or outline it and press ⌫) removes it from this Mac only, after asking; the friend keeps theirs. Your own messages also offer **Undo Send** for 24 hours: it's removed for both of you, and both chats show a quiet "You unsent a message" / "Maya unsent a message" line in its place (also in the Chats tab). One still waiting to leave the Mac never goes. ⋯ → **Delete Conversation…** removes the whole chat from this Mac. Undo Send travels as an encrypted control message between the two margind (its own server frame, so an older Margin never shows it as text); the receiving margind honours it only for that friend's own message, sent less than a day before.
- **Reactions (owner, 2026-12-11):** any text message in a chat, a group or Global takes reactions, one emoji per person: picking another replaces yours, picking yours again takes it back. Right-click a message → **React** offers ❤️ 👍 😂 😮 😢 🔥 (yours ticked, and listed too if it's another) and **More…**, which opens the emoji grid for any emoji; double-clicking a message reacts ❤️. Under the message, a chip for each emoji with how many chose it, tinted when one is yours; clicking a chip gives or takes back yours, and the pointer over it shows who. Nudges, lines about a group, unsent messages and ones that weren't delivered take none, and Undo Send takes a message's reactions with it. Someone reacting to *your* message in a chat or group counts as unread and alerts as a message does ("Maya reacted 🔥 to “tests pass”"; "Reacted to your message" when alerts show names only), until you open the chat; taken back before you look, it's no longer unread. Reactions to other people's messages in a group just show. In chats and groups a reaction travels as an encrypted control message, like Undo Send; in Global the server keeps them with their message, hides those from anyone blocked either way, and never alerts.
- Friend-written text is displayed as plain text (control characters stripped).
- **Spam limits (owner's call 2026-11-22):** only friends can message you, and blocking deletes what they queued. Each account sends at most 60 messages a minute, with receipts, previews and Undo Send on a separate 240 a minute so answering a flood never uses up your own, and 300 a minute in all, however a send is marked. While you're offline, at most 500 messages wait from each friend and 5,000 in all. A message the server turns away for either reason stays in your outbox and goes again 30 seconds later. For any other reason it's Not Delivered (above). A burst from one friend alerts once every 30 seconds; the rest still count as unread. The server also caps GitHub sign-ins at 30 an hour per address, key fetches at 60 an hour per account, and connections at 10 per account.
- **Links and previews (agreed with the owner 2026-11-22):** https and http addresses in any message are underlined and open in the browser; hovering shows the full address. When you send a link, **your** Mac fetches its preview (the page's standard tags: title, a line of detail such as artist · album, site name, and its image shrunk to a small square JPEG) as "Margin link preview", and margind sends it encrypted after the message, so your friend's Mac never contacts the site. The card shows above the text, picture on the left, and its last line is the host the link really opens (not the name the page gave itself); clicking it opens the link. A preview is kept only for that friend's own message, only if its address is a whole link in the text with no user name or password, only within 10 minutes of the message and never replacing one already there, so a card can't claim one site and open another. Your Mac fetches only public https addresses: never this Mac, your network or a local name (checked again on every redirect and for the picture), and a picture is kept only if it's a small JPEG, decoded by the JPEG decoder alone. Settings → Privacy → **Link previews** (on by default) turns fetching off; your links then arrive as plain clickable links. Undo Send removes the preview too.
- **Lost sessions heal (agreed with the owner 2026-11-22):** if this Mac can't read a message because its side of the encrypted session is gone (Margin's data reset, or a server switch in development), it asks the sender's Mac to start a new session from fresh keys and send that message again; the sender's chat keeps it once. The sender's identity key must still match the one pinned, so this never lets a different key in, and a replayed message is never resent. Switching servers no longer deletes sessions.

### Group chat (agreed with the owner 2026-11-30; built the same day)
- **Who:** any of your friends, 3 to 16 people including you. Members don't have to be friends with each other. Start one from New Chat by picking two or more friends; a name is optional ("Maya, Leo and Kai" until one is set).
- **Everyone is equal:** any member can add their own friends, remove anyone and rename the group; anyone can leave. Each change shows as a line in the chat ("Leo added Sam", "Maya renamed the group Weekend hack", "Kai left"). New members see only what's sent after they join.
- **Messages:** text, link previews and Undo Send as in a 1:1 chat. Under your latest message: "Delivered", then "Read by 3" and "Read by everyone" (hover to see who); your read receipts setting applies. The Chats tab mixes groups with 1:1 chats, with stacked avatars; notifications read "Maya in Weekend hack: …".
- **Nudges (2026-12-02):** the same wave (and `/nudge`, `/nudge!`) nudges the whole group; every member's Margin shakes, a member who isn't your friend included (leave the group or set Nudges to Quiet to stop it). Lines read "Maya nudged the group", "You sent the group a very large nudge"; the tab and notification "Maya in Weekend hack: nudged the group". Limits as in a 1:1 chat, counted per group: you nudge each group at most every 10 s (a very large one every 2 minutes), and each Mac keeps at most one from each member in each group every 8 s. A group shakes your Margin at most once every 8 s however many members nudge; every nudge still shows in the chat. Members on 0.1.163–0.1.165 see 👋 as a message until they update.
- **Privacy:** each message is encrypted separately to every member over the existing 1:1 sessions, so the server still sees only 1:1 ciphertext. The server keeps which accounts share a group, to allow relaying between members who aren't friends; it never sees the group's name or messages. Adding, removing and renaming are encrypted messages among members, and each Mac keeps its own member list from them and encrypts only to that, so a member the server adds on its own receives nothing. A member who isn't your friend has their key accepted the first time and pinned; each member's safety number is in the member list.
- **Blocking and friends:** you never see messages from someone you've blocked, in groups too; they aren't told and you both stay members. Removing a friend doesn't take them out of groups you share. Leaving or being removed keeps the history on your Mac ("You left", "You were removed").
- **Server:** a message to a group counts once against the rate limits, not once per member; membership is checked on every relay, and a removed member's queued messages are dropped.
- **In the drawer:** New Chat → **New Group** picks friends (checkmarks) with an optional name, then **Create**. A group's chat shows who sent each run of messages, its lines about changes, and "N people" under the name; clicking the name (or ⋯ → Members) lists the members, each with Safety Number and Remove from Group…, and **Add** for your friends who aren't in it. ⋯ also has Rename…, Leave Group… and Delete Conversation…. Once you've left or been removed, the field gives way to "You're no longer in this group".
- **Everyone updates first:** groups raised Margin's protocol version, so a copy from before them is told to update before it connects again (and does so itself), rather than silently missing group messages.
- **Not in this version:** group pictures, admins, mentions, presence inside a group, history for new members.

### Chats tab (agreed with the owner 2026-11-22; search and New Chat 2026-11-24)
```
┌──────────────────────────────┐
│ [⌕ Search            ]  [✎] │
│ ● Maya Chen         just now │
│   2x on the big fixtures   1 │  ← unread from Maya
│ ○ Jules Martin        3d ago │
│   You: see you tomorrow      │
└──────────────────────────────┘
```
- Every chat with a current friend, most recent first: their dot, name, when the last message was sent, and that message on one line ("You: …" for yours). Unread chats show the count and a brighter preview.
- Click (or Enter on) a chat to open it; Esc comes back here. Friends stays about who's around; this is where an old chat with someone offline is easy to find.
- Previews are decrypted on this Mac from its own store, like the chat itself.
- Empty state: "No chats yet" with a link that opens New Chat.
- **Search (as in Messages):** the field across the top searches as you type. Results replace the list: **Friends** whose name or handle matches (click to open the chat), then **Messages** containing the words, newest first, each with the friend, when, and the words around the match in bold ("You: …" for yours). Only chats with current friends; unsent messages aren't found. margind opens each sealed message on this Mac to search it; nothing about a search leaves the Mac. Clicking a message opens the chat at it: a few messages before it through to the newest, scrolled to the middle, with the message outlined in the accent colour for a moment. The search stays while you're in a chat opened from it, so Back returns to the results; the ✕ in the field or Esc clears it.
- **New Chat:** the compose button beside the field (or ⌘N) opens a picker of every friend by name, with dots and handles, filtered by a "Name or handle" field; picking one opens the chat (empty or not). ‹ or Esc goes back to the list. With no friends yet, it links to Add.

### Global tab (owner, 2026-12-07)
One public room for everyone on Margin, a tab between Chats and Add.
- **Public, and says so:** a line across the top reads "Public: anyone on Margin can read this. It isn't end-to-end encrypted." Unlike chats with friends, the server keeps these messages as text and relays each new one to everyone online. Friends' chats stay end-to-end encrypted.
- **History:** the server keeps the newest 500 messages; older ones are deleted. Opening the tab loads them, newest at the bottom; new ones arrive live.
- **Messages:** each shows the person's picture, name, the time and the text. Everyone's name has a colour of their own (owner, 2026-12-08), one of eight hues picked from their handle, so it's the same on every Mac and every visit; deeper in light mode, lighter in dark, and their initials sit on it until their picture loads. Yours is your accent colour. Text is plain: no links, previews, images or attachments from strangers. One line of up to 500 characters; emoji joined with a zero-width joiner (😵‍💫) are fine.
- **Slow mode:** one message every 5 seconds per person (and at most 120 an hour); while you wait, "Slow mode: you can send again in 3s" shows under the field. A refused message doesn't use up the wait.
- **Reactions:** as in chats (Chat → Reactions), on anyone's message, yours included; at most 30 a minute each. They arrive live, stay with their message, and never notify.
- **Right-click someone's message:** **React** (on yours too), then **Message** them if they're a friend, or **Ask to be friends**; **Report Message** (the report keeps their words, in case the message is gone by the time it's read); **Block @handle**, which hides their messages from you and yours from them, in Global as everywhere else.
- **Quiet:** Global never notifies, never counts as unread and never shakes anything.
- Settings → General → **Show Global** (on by default) hides the tab.
- Deleting your account deletes what you said in Global; your data export includes it.
- Not yet: deleting or banning by the owner, a word filter, more than one room.

### Add tab
```
┌──────────────────────────────┐
│ Add a friend                 │
│ [ github handle    ] [Send]  │
│                              │
│ REQUESTS                     │
│ carol          [✓]  [✕]      │
│ SENT                         │
│ dave           pending       │
└──────────────────────────────┘
```
- Requests go by GitHub handle; a mutual request makes you friends straight away.
- Unknown and blocked handles get the same "not found" (blocks aren't observable).
- **Find friends (agreed with the owner 2026-11-21):** below the requests, a search over everyone on Margin who can be found (handle or GitHub name), each with **Add**, or "Requested" once asked. It never shows you, your friends, anyone who switched it off, anyone who has blocked you or anyone you've blocked, and never shows activity. Everyone is findable by default (the owner's call); Settings → Privacy → **Show me in Find friends** switches it off. The server keeps only that one flag; searches are limited to 300 an hour.
- **Friend actions** are in the chat header's ⋯ menu: **Safety Number** (Signal's 60-digit numeric fingerprint of both identity keys and handles, in three lines of four groups of five, the same on both Macs, to compare in person or on a call), **Remove Friend…**, **Block…** (also unfriends and deletes what they queued for you; to them you look like you're not on Margin) and **Report…** (an optional reason, with "Also block"). Remove and block ask first. Settings → Privacy lists who you've blocked, with **Unblock**.
- **A friend's new identity key (owner's call 2026-11-22):** trusted in the background, as Signal does by default, so messaging keeps working with nothing to accept. margind takes the key the server has for them now (a message from a different key is checked against it first), starts a new session, and has anything unreadable sent again. Their safety number changes with it; nothing is shown about the change. The trade-off: a compromised server could swap in its own key unnoticed unless you compare safety numbers.
- **Signing in on another Mac (2026-11-22):** one account lives on one Mac at a time; this is not multi-device. Signing in with GitHub on a new Mac, after reinstalling macOS, or after Margin's data folder was wiped moves the account there with that Mac's new identity key: the server swaps the key bundle and drops the old prekeys, but only within 10 minutes of a sign-in, so a session token kept from before can't move it. The old Mac is signed out at once with "You signed in on another Mac." on the sign-in screen (if it was off, it finds itself signed out when it next connects, without the line); its chats stay in its data folder, and signing in there again moves the account back. History doesn't move: the new Mac starts with empty chats. Messages friends sent that were still waiting for the old key are dropped by the server and each becomes a request to its sender to send it again, which their Mac does on a new session (a message they've since deleted or unsent isn't); receipts, previews and Undo Send waiting for the old key are dropped. Friends heal as for any new identity key, above.

### Settings (⚙)
```
┌──────────────────────────────┐
│ ⓐ Andreas                  › │  account card → Account
│   @aplaino · Margin account  │
│ ┌──────────────────────────┐ │
│ │ ⚙ General              › │ │
│ │ ◐ Appearance           › │ │
│ │ ▥ Placement            › │ │
│ └──────────────────────────┘ │
│ ┌──────────────────────────┐ │
│ │ 🔔 Notifications        › │ │
│ │ ✋ Privacy & Security   › │ │
│ │ 🔨 Connected Tools      › │ │
│ └──────────────────────────┘ │
│ │ Quit Margin              │ │
└──────────────────────────────┘
‹ General
OPEN MARGIN WITH  Hover ◉  Click ◉  ⌥M from anywhere ◉
Open at login ◉ · Version 0.1.x  Check for Updates
CRASH REPORTS  Send reports [Ask after a crash ▾] · How Margin works  Show
```
- **Organised like System Settings (owner's call, 2026-11-22):** your account on a card at the top, then categories with coloured icon tiles in two groups, each opening its own page of grouped cards (label left, control right, switches for on/off). The drawer is too narrow for System Settings' sidebar beside a page, so, as on iPhone, the list opens one page at a time; ‹ or Esc goes back.
- **Pages:** **Account** (name and handle; status, the presence dot and what you're doing as close friends see it, or Invisible; token total; friends and how many are online; export your data, sign out, delete account. Plain rows like the other pages: it replaced the separate profile page, owner's call 2026-11-22); **General** (language; open with hover, click, ⌥M; token total unit or scientific notation; open at login; version and updates; crash reports; how Margin works; what's new); **Appearance** (Auto, Light, Dark; theme gallery; accent colour; custom theme); **Placement** (screen edge, corner or menu bar; fade; reset position; dots); **Notifications** (new messages: Margin's own alerts or macOS notifications, never both; show a preview, the name only, or for Margin's own a glow only; pause alerts; while macOS notifications are chosen but not allowed, a note and **Open System Settings**); **Privacy & Security** (invisible; Find friends; read receipts; link previews; what friends see; music; project names; close friends; blocked; repo overrides); **Connected Tools**.
- **Connected tools:** Claude Code, Codex, OpenCode, Gemini CLI, Qwen Code, Factory, CodeBuddy, Qoder, Kimi Code, Cursor, Ollama, LM Studio and the shell; tools that aren't installed are marked "not found". Ollama and LM Studio install nothing: margind watches their local servers while they're ticked (on by default when installed) and shows the model, never a project or tokens. For the rest, turning one on explains what will change ("adds a hook to ~/.claude/settings.json"), asks, backs the file up, then installs. Turning it off removes only Margin's entry. Margin's hooks print nothing into Claude's context.
- **Dots (owner, 2026-12-08):** Placement → **Dots**. **Show up to**: in the menu bar 3, 6 (default), 9 or 12; on the strip (edge or corner) 6, 12 (default), 18 or 24; past it, the rest show as +N. **Layout**: **Line** (default) or **Cluster**: two rows in the menu bar (smaller dots, so they fit its height, at half the width) or two columns on the strip (twice as wide, half as tall). **Unread**: **Ring and count** (default), **Ring the sender** or **Count**. A ring in the unread colour round a friend's dot means they've written, and with a ring friends with something unread come first, so their ring is never past the +N. With rings alone the count still shows whenever a ring can't say it all (a group, or someone offline or past the limit), so nothing unread is ever invisible.
- **Updates (owner, 2026-12-07; reworked 2026-12-08):** installed copies check at launch, hourly, and whenever the drawer opens (at most every 5 minutes), and download updates on their own. A downloaded update installs (relaunching Margin where it was) as soon as the drawer is closed. While the drawer is open, a band under the tabs follows it: "Downloading Margin 0.1.204…", then "Margin 0.1.204 is ready" with **Update Now**; otherwise it waits for the drawer to close.
- **What's New (owner, 2026-12-07; every update since 2026-12-08):** the first time the drawer opens after any update, What's New comes first: the hand-written highlights (symbol, title, a line each; in every language) while their edition is new to you, then each release since the one you last saw, newest first, with its changes. Those are the release's own notes: `scripts/release-notes.ts` puts the last 15 releases' commit subjects (as on GitHub's Releases page, in English) into the app at release time. Someone who skipped a few updates sees all of them; someone updating from before this existed sees just the new release. **Got it** marks them seen. A fresh install never sees it, since setup covers the same ground. General → **What's New** shows the highlights and every release the app carries.
- **Crash reports (agreed with the owner 2026-11-21):** General → **Crash reports: Ask after a crash** (default) | Always send | Never send, with a line on what a report holds. margind keeps a report when it crashes (an unexpected error: it writes the report, exits, and the app restarts it), when macOS writes a crash report for Margin or margind, and for serious errors it survives (presence withheld by the privacy check, a failed token scan, keys that can't be pinned, a message that can't be decrypted, a server frame or request that fails unexpectedly, hooks that can't be updated; being offline doesn't count). A report holds the app and macOS versions, which part, what broke, the stack or crashed thread, and margind's last 50 log lines, and is scrubbed on the Mac first: paths, your and friends' handles and names, repo names, local folders, emails, URL queries and anything token-like are removed. It carries a random install id, never an account. **Freezes** are kept too (built 2026-11-22, TESTING.md Gaps §4): margind pings the app every 2 s and the app answers from its main thread; after 5 s without an answer margind samples the app's main thread from outside (`/usr/bin/sample`) and, once it's over, keeps a hang report with how long it lasted, the placement, whether the drawer was open or an alert up, the main thread's stack (no addresses or paths) and the log lines. An alert that blocks the drawer with none of it on screen for 30 s counts the same way. Not a hang: the app's main thread waiting idle, the 15 s after the Mac wakes, quitting or relaunching for an update, and an app that hasn't answered once yet; at most one sample every 10 minutes. Hangs follow errors, not crashes: they never bring up the crash alert, and wait like other errors. After a crash Margin asks once: **Send Report** / **Don't Send**, with **Always send reports**; errors that aren't crashes wait (up to 20) and go with the next report you send, or from Settings, which shows "N reports waiting · Send · Discard". On Ask, waiting errors are also asked about inside the drawer (owner's call, 2026-11-22: a quiet beta otherwise sent nothing): once the oldest has waited three hours, so a burst is one question, and at most once a day after you last answered. It's a card under the tabs, never a window or notification: **Something went wrong in the background**, the same line on what a report holds, **Send Report** / **Don't Send** / **Always send reports**, and **Show**, which lists exactly what would be sent. Don't Send discards them, so the same ones never ask again. A waiting crash is asked about the usual way and the errors go with it. Frames in stacks keep their file and line (a package's path inside node_modules, or the file's name), never the folders above. The macOS version is the real one (`sw_vers`), written as macOS's own crash reports write it. The server takes at most 64 KB per report, 30 a day per install and 100 an hour per address; new install ids share 1,000 an hour, and a hard ceiling of 5,000 an hour caps everything stored (owner's call, 2026-11-21: a flood can cost an hour of reports, never unbounded storage, so known installs are not exempt). It keeps them 90 days, and only the release token can read them (`bun run crashes`).
- **Theme:** a gallery of ten tiles, each shown as a miniature drawer, like the Appearance tiles in System Settings. A theme sets colours, fonts and weights, corner shapes, the panel material (solid or frosted glass) and texture, and the dots' shape and colours; each has a light and a dark version, picked by **Appearance** (System, Light, Dark).
  Each theme owns one idea, so no two look alike (owner, 2026-12-06):
  - **Graphite** (default): plain macOS: SF Pro, the greys System Settings uses, a fully solid panel.
  - **Glass**: heavy frost: what's behind blurs to soft colour under a milky tint, with a fine white edge.
  - **Paper**: a printed page: warm cream with a faint grain, New York serif throughout, ink-dark text; dark is the same page by lamplight.
  - **Terminal**: a phosphor screen: green on black with scanlines, SF Mono, square corners and square dots; light is Terminal's Man Page (black on pale yellow).
  - **High Contrast**: pure black or white, heavy type, 2-point borders, ring dots.
  - Mac-styled, after each era's look with our own names, never Apple's (agreed with the owner 2026-11-22):
    - **Classic**: late-'90s platinum grey, black outlines, bevelled edges, square corners and dots, heavy type.
    - **Gel**: early Mac OS X pinstripes with a gel shine across the top, soft rounded shapes; dark is its graphite.
    - **Modern Glass**: today's glass, drawn with macOS 26's own Liquid Glass material: almost clear, a bright rim that catches the light, very round corners.
    - **Midnight**: a night sky: navy rather than grey, cool blue-grey text, a moonlit mint for in a tool; always dark (the window is dark too, so system controls match).
  - **Custom**: opens the editor (also Settings → Edit custom theme…). One custom theme, saved on the Mac: **Start from** any theme, then change **Colours** (background, panels, text, borders, accent), **Text** (system, rounded, serif, monospaced or any installed typeface; light, regular or medium; 85–125% size), **Shapes** (roundness from square to round; frosted glass on or off) and **Dots** (circle, square, diamond or ring; 80–180% size; colours for in a tool, idle and unread). Changes apply at once; anything unchanged follows the starting theme's light and dark versions; **Reset** clears the changes.

  **Visual rules (2026-11-22):** a corner nested inside the panel follows its curve (`Theme.nested`: the panel's radius minus how far in it sits, at least 4 pt); borders are partly transparent so they blend into any background (a custom border is applied at 45%); icons beside text take the text's weight; scrolling lists fade out softly at the top and bottom, within their own padding; and content that swaps (Settings pages, Add → Requested) blurs across, with unread counts rolling to the new number. **Every button answers the pointer (owner's call 2026-12-17)**, in the theme's own colours: a button with no fill of its own (an icon, plain text, a settings row, a tab, the nudge wave) gets a rounded fill in the theme's hover colour; one with its own fill (an accent button, a card, a swatch) lifts, lighter in a dark theme and darker in a light one; text links are the theme's accent and underline under the pointer. Pressing deepens each. List rows, the back arrow and the message tab keep the hover they had. Menus are macOS's own.

  Laid out like System Settings → Appearance (owner's call, 2026-11-22): titled groups on rounded cards, label left and control right; **Appearance** as three picture tiles (Auto, Light, Dark), the theme gallery, and **Accent colour** as a row of circles (blue, purple, pink, red, orange, yellow, green, graphite) with a white centre on the selected one and its name underneath. The custom theme editor uses the same cards; each colour is a swatch that opens a palette in place, with a hex box and **Other…** for the macOS colour window (Margin is brought forward for it, and a hover-opened drawer stays open while it's showing; SwiftUI's own colour picker can't open from the drawer).

  The **accent** is separate and works with every theme (a custom theme can override it): your chat bubbles, buttons and the selected tab. Presence dots are green for in a tool and amber for idle unless a custom theme changes them, and then the chosen colours and shape apply everywhere (strip, menu bar, rows, profile). Idle is always half-filled, so it never depends on colour alone. Every colour, font, size and shape comes from the theme definition (`apps/mac/Sources/Margin/Theme.swift`, `CustomTheme.swift`); nothing is hard-coded in views, so adding a theme is adding a value.
- **Privacy:** as in KNOWLEDGE.md — invisible, which fields friends see, close friends only (others see online/idle), per-repo "hidden" or "always private".

## 6. First launch

A few dots in the menu bar or a strip at the screen edge are easy to miss, so the first time Margin runs it opens a **welcome window** in the middle of the screen (the only window it ever opens on its own; agreed with the owner 2026-11-21, reworked 2026-12-07): the icon, "Welcome to Margin", one line on what it does, and **Where should it live?** with two picture tiles, **Menu bar** (beside the notch; preselected and marked **Recommended** for new installs, since it's the easiest to find) and **Screen edge**, noting it can be changed in Settings. Under them, a note on why macOS may have asked about opening it (the beta isn't notarized yet; Margin is open source and asks before changing anything). People who finished setup before this existed never see it, and nobody's placement changes on update.

**Get started** (or closing the window) doesn't open anything yet: a **callout** hangs under the menu bar item (or beside the strip, pointing at it) in the accent colour: "Margin lives up here. Click the dots to open it. Or press ⌥M from anywhere. Setup carries on inside." The item pulses once. It stays until the drawer opens (clicking the callout opens it too), so the first thing people do is find Margin where it'll be from then on.

The rest is shown inside the expanded drawer, each page marked "Step n of 4":

```
1. How Margin works    2. Sign in             3. Connect tools        4. Add friends       You're set
five short pages:      Enter this code on     ☑ Claude Code           [ github handle ]    ✓ where Margin lives
where it lives,        github.com/login/      ☑ Codex                 [Send]               ⌥M from anywhere
opening it, a          device                 ☐ OpenCode (not found)                       the gear is Settings
friend's card,         ┌──────────┐           ☐ Shell (zsh)           [Continue]           opens at login
talking, what          │ ABCD-1234│           [Continue]                                   [Start using Margin]
friends see            └──────────┘
```
- The guide (also in Settings any time) follows the placement: "In your menu bar" with a picture of the dots by the notch, or "On the edge of your screen" with the strip. Its pages: where Margin lives; opening it (click the dots, or hover over or click the strip; ⌥M; the keys); a friend's card (working in green, approval in amber, waiting in the accent, the project, tool, model, song and last 14 days); talking (chats and groups, end-to-end encrypted, nudges, Global); what friends see.
- Tools that aren't installed are shown as "not found" and can't be enabled.
- **You're set** says where Margin lives and how to open it, ⌥M, that the gear is Settings, and that Margin opens at login; **Start using Margin** ends setup on Friends.

## 7. States

| State | Strip | Expanded |
|---|---|---|
| Signed out | ○ | First-launch flow ("You signed in on another Mac." when that's why) |
| Daemon not running | ○ | "Margin's background service isn't running" + Restart |
| Offline (no network) | dots greyed | Banner "Offline — reconnecting"; chat queues messages |
| Server needs a newer app | ○ | "Update Margin" with link (protocol version mismatch) |
| No friends | (strip with no dots) | Friends tab empty state pointing to Add |

## 8. Activity sources (v1)

Claude Code, Codex, OpenCode, Gemini CLI, Qwen Code, Factory, CodeBuddy, Qoder, Kimi Code, Cursor and the shell (zsh/bash) report activity through hooks/plugins; Ollama and LM Studio are watched through their local servers (KNOWLEDGE.md §3). When several are active, friends see a coding tool first, then a local model, then the shell. What you're listening to comes from Spotify and Music on the Mac (KNOWLEDGE.md §3). **Not in v1:** VS Code, a TUI, the Claude Code status line. A `margin` CLI exists only for diagnostics (`margin doctor`).

## 9. Defaults

| Setting | Default |
|---|---|
| Edge | Right |
| Vertical position | Middle; near the top if the Dock is on the same edge (until dragged) |
| Open with hover / click / hotkey | On / On / On |
| Hotkey | ⌥M |
| Hover intent delay | 250 ms |
| Collapse after pointer leaves | 400 ms |
| Max dots | 12, then +N |
| Fade the strip when nobody's online | On |
| Hide in full-screen apps | Off |
| Corner, new messages | Peek out |
| Friends coming online | Off |
| Nudges | Shake |
| New messages | Margin's own alerts, with a preview |
| Invisible | Off |
| Friends see | Tool, model, repo, working or waiting, kind of work, subagents, time, tokens, prompts |
| Music | Share what you're listening to, from Spotify and from Music: on |
| Project names | None (private projects read "private project") |
| Theme | Graphite, System appearance, blue accent |
| Audience | Everyone (not close friends only) |
| Connected tools | Chosen during first launch |
| Language | The Mac's own (System Settings → General → Language & Region), English otherwise |
| Token total | Millions (118.7M) |

## 9a. Languages (agreed with the owner 2026-11-22)

The Mac app speaks English, Spanish, Simplified Chinese, Japanese and Greek, following the Mac's language order. Settings → General → **Language** picks one for Margin alone (System, or each language named in itself: English, Español, 简体中文, 日本語, Ελληνικά); it's the same per-app setting as System Settings → General → Language & Region → Applications, so the two never disagree. A change applies when Margin next opens, with **Relaunch Now** beside it. Names, handles, repos, messages, tool and model names stay as they are, and so do the error messages margind sends (English for now). The website stays in English. Translations were drafted by Claude and need a native speaker's read before a release that advertises them.

## 10. Distribution

Margin edits other tools' config files to install hooks, so it ships as a signed, notarized direct download and via Homebrew, not the Mac App Store.
