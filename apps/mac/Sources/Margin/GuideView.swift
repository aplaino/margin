import SwiftUI

// How Margin works, in five short pages: where it lives, opening it, a friend's card, talking,
// and what friends see. Shown after the welcome on first launch, and from Settings any time.
struct GuideView: View {
  var onDone: () -> Void
  // During setup, its place among the steps ("Step 1 of 4").
  var step: Int?
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var page = 0

  private let pages = 5

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        if let step {
          Text("Step \(step) of 4 · How Margin works").font(theme.caption).foregroundStyle(theme.tertiary)
        } else {
          Text("How Margin works").font(theme.caption).foregroundStyle(theme.tertiary)
        }
        Spacer()
        Button("Skip", action: onDone).buttonStyle(.hoverFill(bleed: 6)).font(theme.caption).foregroundStyle(theme.secondary)
      }
      illustration
        .frame(maxWidth: .infinity, minHeight: 130)
        .background(RoundedRectangle(cornerRadius: theme.controlRadius + 2).fill(theme.surface))
      Text(title).font(theme.title)
      Text(text).font(theme.small).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
      Spacer()
      HStack(spacing: 6) {
        ForEach(0..<pages, id: \.self) { index in
          Circle().fill(index == page ? theme.text : theme.border).frame(width: 6, height: 6)
        }
        Spacer()
        if page > 0 {
          Button("Back") { page -= 1 }.buttonStyle(.hoverFill(bleed: 6)).foregroundStyle(theme.secondary)
        }
        Button {
          if page == pages - 1 { onDone() } else { page += 1 }
        } label: {
          Text(page == pages - 1 ? "Got it" : "Next").fontWeight(.semibold).foregroundStyle(theme.onAccent)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: theme.controlRadius).fill(theme.accent))
        }
        .buttonStyle(.hoverLift)
      }
    }
    .padding(.horizontal, 20).padding(.vertical, 22)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var menuBar: Bool { model.prefs.menuBar }
  // A friend's name in the card example.
  private let example = "Kai"

  private var title: LocalizedStringResource {
    switch page {
    case 0: menuBar ? "In your menu bar" : "On the edge of your screen"
    case 1: "Opening it"
    case 2: "A friend’s card"
    case 3: "Talking"
    default: "What friends see"
    }
  }

  private var text: LocalizedStringResource {
    switch page {
    case 0:
      menuBar
        ? "Margin is the few dots at the top right of your screen, beside the notch: one for each friend in a coding tool, half-filled when they’re idle, with your unread count beside them. Move it to the screen edge any time in Settings → Placement."
        : "Margin is the thin strip on the edge of your screen: a dot for each friend in a coding tool, half-filled when they’re idle, with your unread count underneath. Drag it up or down, or across to the other edge; it stays on every Space."
    case 1:
      "\(openWays) Click a friend for their profile, or Chats to talk. With the keyboard: ↑ and ↓ move, Return opens, Tab or ⌘1–5 switch tabs and Esc steps back. Margin never takes focus from your work unless you open it with ⌥M or start typing."
    case 2:
      "What their agent is doing, in colour: working in green, asking for approval in amber, waiting on them in your accent. Then the project, the tool and model, the song they’re playing, and their last 14 days in a line. Their profile has the rest."
    case 3:
      "Chat with a friend or a group, end-to-end encrypted. Send a nudge with the wave, or hold it for a very large one. Global, beside Chats, is one public room for everyone on Margin."
    default:
      "The tool and model, whether your agent is working or waiting, how long you’ve been at it, your token numbers, the song you’re playing and the repo when it’s public (or a name you give a private one). Never your code, prompts, files or branches. Change any of it in Settings → Privacy, or go invisible."
    }
  }

  // "Click the dots or press ⌥M to open the drawer.", in the language's own list style.
  private var openWays: String {
    var ways: [String] = []
    if menuBar {
      ways.append(String(localized: "click the dots"))
    } else {
      if model.prefs.openOnHover { ways.append(String(localized: "hover over the strip")) }
      if model.prefs.openOnClick { ways.append(String(localized: "click it")) }
    }
    if model.prefs.openOnHotkey { ways.append(String(localized: "press ⌥M")) }
    guard !ways.isEmpty else { return String(localized: "Turn on a way to open it in Settings.") }
    let sentence = String(localized: "\(ways.formatted(.list(type: .or))) to open the drawer.")
    return sentence.prefix(1).uppercased() + sentence.dropFirst()
  }

  @ViewBuilder private var illustration: some View {
    switch page {
    case 0:
      if menuBar {
        VStack(spacing: 0) {
          HStack(spacing: 5) {
            Spacer()
            Capsule().fill(.black).frame(width: 46, height: 12).padding(.trailing, 8)
            ForEach(0..<3, id: \.self) { index in PresenceDot(index == 2 ? .idle : .tool, size: 6) }
            Text(verbatim: "2").font(theme.font(9, bold: true)).foregroundStyle(theme.unread)
            Image(systemName: "wifi").font(theme.font(9)).foregroundStyle(theme.tertiary).padding(.leading, 6)
            Spacer().frame(width: 14)
          }
          .frame(height: 20)
          .background(theme.text.opacity(0.08))
          Image(systemName: "arrow.up").font(theme.font(14, bold: true)).foregroundStyle(theme.accent).padding(.top, 10)
            .offset(x: 18)
          Spacer()
        }
      } else {
        HStack(spacing: 14) {
          VStack(alignment: .trailing, spacing: 11) {
            Text("in a tool").font(theme.caption).foregroundStyle(theme.secondary)
            Text("idle").font(theme.caption).foregroundStyle(theme.secondary)
            Text("unread").font(theme.caption).foregroundStyle(theme.secondary)
          }
          miniStrip(dots: [true, true, false], unread: 2, glow: false)
        }
      }
    case 1:
      HStack(spacing: 0) {
        Spacer()
        miniPanel
        if !menuBar { miniStrip(dots: [true, true, false], unread: 0, glow: false) }
      }
    case 2:
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 4) {
          Text("editing").font(theme.font(11.5, bold: true)).foregroundStyle(theme.inTool)
          Text(verbatim: "· maya/tidepool").font(theme.small).foregroundStyle(theme.secondary)
        }
        Text("needs approval").font(theme.font(11.5, bold: true)).foregroundStyle(theme.idle)
        Text(String(localized: "waiting on \(example)")).font(theme.font(11.5, bold: true)).foregroundStyle(theme.accent)
        HStack(alignment: .bottom, spacing: 6) {
          Sparkline(daily: [2, 5, 0, 3, 7, 2, 0, 4, 6, 8, 4, 3, 6, 7])
          Text(String(localized: "\(String(2))× usual")).font(theme.caption).foregroundStyle(theme.tertiary)
        }
        .padding(.top, 2)
      }
    case 3:
      VStack(alignment: .leading, spacing: 6) {
        Text("shipped the parser!").font(theme.caption)
          .padding(.horizontal, 9).padding(.vertical, 5)
          .background(RoundedRectangle(cornerRadius: theme.bubbleRadius).fill(theme.surface))
        HStack(spacing: 8) {
          Spacer()
          Text("nice!").font(theme.caption).foregroundStyle(theme.onAccent)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: theme.bubbleRadius).fill(theme.accent))
          Image(systemName: "hand.wave").font(theme.font(13)).foregroundStyle(theme.secondary)
        }
        Label("Global", systemImage: "globe").font(theme.caption).foregroundStyle(theme.secondary)
      }
      .frame(width: 170)
    default:
      VStack(alignment: .leading, spacing: 6) {
        Label { Text(verbatim: "Claude Code · maya/tidepool") } icon: { Image(systemName: "checkmark") }.font(theme.caption)
        Label("working or waiting", systemImage: "checkmark").font(theme.caption)
        Label("48.1M tokens", systemImage: "checkmark").font(theme.caption)
        Label("code, prompts, files", systemImage: "xmark").font(theme.caption).foregroundStyle(theme.tertiary)
      }
      .foregroundStyle(theme.text)
    }
  }

  private func miniStrip(dots: [Bool], unread: Int, glow: Bool) -> some View {
    VStack(spacing: 7) {
      ForEach(Array(dots.enumerated()), id: \.offset) { _, active in
        PresenceDot(active ? .tool : .idle, size: 6)
      }
      if unread > 0 { Text("\(unread)").font(theme.font(8, bold: true)).foregroundStyle(theme.unread) }
    }
    .padding(.vertical, 9)
    .frame(width: 12)
    .themeSurface(UnevenRoundedRectangle(topLeadingRadius: theme.stripRadius, bottomLeadingRadius: theme.stripRadius), theme)
  }

  private var miniPanel: some View {
    VStack(alignment: .leading, spacing: 5) {
      RoundedRectangle(cornerRadius: 1).fill(theme.text).frame(width: 44, height: 3)
      ForEach(0..<3, id: \.self) { row in
        HStack(spacing: 4) {
          Circle().fill(row == 2 ? theme.idle : theme.inTool).frame(width: 4, height: 4)
          RoundedRectangle(cornerRadius: 1).fill(theme.secondary).frame(width: row == 1 ? 34 : 48, height: 2.5)
        }
      }
    }
    .padding(10)
    .themeSurface(UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8), theme)
  }
}
