import SwiftUI

// Global: one public room for everyone on Margin, beside Chats. Each person's name has a
// colour of their own (the same on every Mac), so a conversation is easy to follow; yours is
// your accent colour. It says plainly that it's
// public and not end-to-end encrypted. One line of up to 500 characters, one message every 5
// seconds; nothing here ever notifies. Right-click someone's message to report them, block
// them (which hides them here too), message a friend or ask someone to be friends.
struct GlobalView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var scheme
  @State private var draft = ""
  @State private var reported: Set<String> = []
  // The message whose More… emoji grid is open, to react with any emoji.
  @State private var reactingTo: String?
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 0) {
      Label("Public: anyone on Margin can read this. It isn’t end-to-end encrypted.", systemImage: "globe")
        .font(theme.caption).foregroundStyle(theme.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(theme.surface)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          if model.globalMessages.isEmpty {
            Text("Nobody has said anything yet. Say hello.").font(theme.small).foregroundStyle(theme.tertiary)
              .padding(.top, 8)
          }
          ForEach(model.globalMessages) { message in
            row(message)
          }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
      }
      .defaultScrollAnchor(.bottom)
      .edgeFade(8)
      composer
    }
    .onAppear { model.request("global.history") }
  }

  private func row(_ message: GlobalMessage) -> some View {
    let mine = message.from == model.me?.handle
    return HStack(alignment: .top, spacing: 8) {
      let color = mine ? theme.accent : personColor(message.from)
      Avatar(handle: message.from, name: message.displayName, size: 22, color: color)
      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(verbatim: message.displayName).font(theme.font(12, bold: true))
            .foregroundStyle(color).lineLimit(2)
          Text(Format.readTime(message.sentAt, in: model.timeZone)).font(theme.font(10)).foregroundStyle(theme.tertiary)
          Spacer(minLength: 0)
        }
        // Plain text: no links or previews from strangers.
        Text(verbatim: message.text).font(theme.small)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
          .popover(
            isPresented: Binding(get: { reactingTo == message.id }, set: { if !$0 { reactingTo = nil } }), arrowEdge: .top
          ) {
            EmojiGrid { emoji in
              EmojiGrid.used(emoji)
              model.reactGlobal(message, emoji)
              reactingTo = nil
            }
          }
        if let reactions = message.reactions, !reactions.isEmpty {
          ReactionChips(
            reactions: reactions, me: model.me?.handle, name: { model.name($0) },
            toggle: { model.reactGlobal(message, $0) })
            .padding(.top, 2)
        }
        if reported.contains(message.id) {
          Text("Reported. Thank you.").font(theme.font(10)).foregroundStyle(theme.tertiary)
        }
      }
    }
    .contentShape(Rectangle())
    .simultaneousGesture(TapGesture(count: 2).onEnded { model.reactGlobal(message, Reactions.doubleClick) })
    .contextMenu {
      ReactMenu(
        mine: message.reactions?.first { $0.by == model.me?.handle }?.emoji,
        pick: { model.reactGlobal(message, $0) }, more: { reactingTo = message.id })
      if !mine {
        Divider()
        menu(message)
      }
    }
    .accessibilityElement(children: .contain)
  }

  // Eight hues that stay readable on the panel: deeper in light mode, lighter in dark.
  private static let palette: [(light: (Double, Double, Double), dark: (Double, Double, Double))] = [
    ((0, 102, 204), (100, 170, 255)),
    ((128, 64, 200), (190, 145, 255)),
    ((196, 36, 116), (255, 125, 185)),
    ((184, 86, 0), (255, 165, 85)),
    ((0, 122, 122), (80, 210, 200)),
    ((36, 128, 52), (110, 210, 125)),
    ((70, 78, 196), (145, 155, 255)),
    ((146, 106, 0), (232, 192, 82)),
  ]

  private func personColor(_ handle: String) -> Color {
    let pair = Self.palette[Format.colorIndex(handle, count: Self.palette.count)]
    let (r, g, b) = scheme == .dark ? pair.dark : pair.light
    return Color(red: r / 255, green: g / 255, blue: b / 255)
  }

  @ViewBuilder private func menu(_ message: GlobalMessage) -> some View {
    if model.friend(message.from) != nil {
      Button("Message \(message.displayName)") { model.openChat(message.from) }
    } else if !model.requests.outgoing.contains(message.from) {
      Button("Ask \(message.displayName) to be friends") {
        model.request("friend.request", ["handle": message.from])
      }
    }
    Divider()
    Button("Report Message") {
      reported.insert(message.id)
      model.request("global.report", ["id": message.id])
    }
    Button("Block @\(message.from)") {
      model.request("block", ["handle": message.from])
      model.globalMessages.removeAll { $0.from == message.from }
    }
  }

  // The field, and while slow mode holds you back, how long until you can send again.
  private var composer: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let wait = waitSeconds(now: context.date)
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .bottom, spacing: 6) {
          TextField("Message everyone", text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...4)
            .focused($focused)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: theme.nested(10)).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: theme.nested(10)).strokeBorder(theme.border, lineWidth: theme.borderWidth))
            .onSubmit(send)
            .onChange(of: draft) {
              // One line only, as the server takes it; at most 500 characters.
              let line = draft.replacingOccurrences(of: "\n", with: " ")
              if line != draft || line.count > 500 { draft = String(line.prefix(500)) }
            }
          EmojiButton(text: $draft) { focused = true }
        }
        if let wait {
          Text("Slow mode: you can send again in \(wait)s").font(theme.font(10.5)).foregroundStyle(theme.tertiary)
        } else if let result = model.results["global.send"], !result.ok, let error = result.message {
          Text(verbatim: error == "slow down" ? String(localized: "Slow down: one message every 5 seconds") : error)
            .font(theme.font(10.5)).foregroundStyle(theme.danger)
        }
      }
      .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 8)
    }
  }

  private func waitSeconds(now: Date) -> Int? {
    guard let sent = model.globalSentAt else { return nil }
    let left = 5 - now.timeIntervalSince(sent)
    return left > 0 ? Int(left.rounded(.up)) : nil
  }

  private func send() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, waitSeconds(now: .now) == nil else { return }
    model.sendGlobal(text)
    draft = ""
    focused = true
  }
}
