import AppKit
import SwiftUI

struct ChatView: View {
  var handle: String
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var draft = ""
  @FocusState private var focused: Bool
  @State private var showingSafety = false
  // A group's members, and whose safety number is showing (a friend's chat: theirs).
  @State private var showingMembers = false
  @State private var safetyOf: String?
  // The search result this chat was opened at, outlined for a moment.
  @State private var found: String?
  private static let end = "end"
  // Whether the bottom of the chat is in view (or nearly), as you last scrolled.
  @State private var atBottom = true
  // The message whose More… emoji grid is open, to react with any emoji.
  @State private var reactingTo: String?

  var body: some View {
    let friend = model.friend(handle)
    let group = model.group(handle)
    let title = model.chatTitle(handle)
    let messages = model.conversations[handle] ?? []
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: 8) {
        BackButton("Back to friends") { model.chatWith = nil }
        VStack(alignment: .leading, spacing: 2) {
          Button {
            if group != nil { showingMembers.toggle() } else { model.openProfile(handle) }
          } label: {
            Text(verbatim: title).font(theme.bodyBold)
          }
          .buttonStyle(.hoverFill(bleed: 6))
          .accessibilityHint(group != nil ? "Shows who’s in the group" : "Shows their profile")
          if let group {
            Text(group.active ? "\(group.members.count) people" : "You’re no longer in this group")
              .font(theme.caption).foregroundStyle(theme.secondary)
          }
          if let friend {
            Group {
              let ago = Format.ago(friend.lastSeenAt)
              if friend.isOnline || ago.isEmpty {
                Text(Format.what(friend.presence, who: Format.firstName(friend.displayName)))
              } else {
                Text("offline · last seen \(ago)")
              }
            }
            .font(theme.caption).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
            if let tokens = friend.presence.tokens {
              Text("\(Format.tokens(tokens)) tokens").font(theme.mono).foregroundStyle(theme.tertiary)
            }
          }
        }
        Spacer()
        Menu {
          if let group {
            Button("Members") { showingMembers = true }
            if group.active {
              Button("Rename…") { rename(group) }
              Button("Leave Group…") { leave(group) }
            }
            Divider()
            Button("Delete Conversation…") { model.deleteConversation(handle) }
          } else {
            Button("Safety Number") { showSafety(handle) }
            Divider()
            Button("Delete Conversation…") { model.deleteConversation(handle) }
            Button("Remove Friend…") { confirm(.remove, friend?.displayName ?? handle) }
            Button("Block…") { confirm(.block, friend?.displayName ?? handle) }
            Button("Report…") { report(friend?.displayName ?? handle) }
          }
        } label: {
          Image(systemName: "ellipsis.circle").font(theme.font(14)).foregroundStyle(theme.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Actions for \(title)")
      }
      .padding(.horizontal, 10).padding(.vertical, 12)
      if let group, showingMembers { members(group) }
      if showingSafety, let safetyOf { safetyNumber(safetyOf, model.name(safetyOf)) }
      Divider().overlay(theme.divider)

      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 0) {
            VStack(spacing: 6) {
              ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                // When each stretch of conversation began, as in Messages.
                if Format.startsSegment(message.sentAt, after: index > 0 ? messages[index - 1].sentAt : nil, in: model.timeZone) {
                  Text(Format.time(message.sentAt, in: model.timeZone)).font(theme.font(10.5)).foregroundStyle(theme.tertiary)
                    .padding(.top, index > 0 ? 8 : 0).padding(.bottom, 4)
                }
                // In a group, who's talking, above the first of their messages in a row.
                let previous = index > 0 ? messages[index - 1] : nil
                let sender = message.inGroup && message.incoming && !message.isEvent && !message.unsent
                  && (previous?.from != message.from || previous?.isEvent == true)
                bubble(message, sender: sender).id(message.id)
              }
            }
            .padding(12)
            // Below the padding, so scrolling here clears the fade with the last status line.
            Color.clear.frame(height: 0).id(ChatView.end)
          }
        }
        .edgeFade(10)
        .defaultScrollAnchor(.bottom)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 60
        } action: { _, near in
          atBottom = near
        }
        .onAppear { jump(proxy, in: messages) }
        // Your own message always brings the chat to the bottom; theirs, and a status line
        // under yours, only while you're there already, not while you've scrolled up to read.
        .onChange(of: messages.count) {
          if jump(proxy, in: messages) { return }
          if atBottom || messages.last?.incoming == false { proxy.scrollTo(ChatView.end, anchor: .bottom) }
        }
        .onChange(of: messages.last?.state) {
          if atBottom { proxy.scrollTo(ChatView.end, anchor: .bottom) }
        }
        .onChange(of: messages.last?.preview?.url) {
          if atBottom { proxy.scrollTo(ChatView.end, anchor: .bottom) }
        }
        .onChange(of: messages.last?.reactions) {
          if atBottom { proxy.scrollTo(ChatView.end, anchor: .bottom) }
        }
        .onChange(of: model.cursor) {
          if let cursor = model.cursor { proxy.scrollTo(cursor) }
        }
      }

      Divider().overlay(theme.divider)
      if let group, !group.active {
        Text("You’re no longer in this group").font(theme.small).foregroundStyle(theme.secondary)
          .padding(.vertical, 12)
      } else {
        compose(title)
      }
      if let error = model.results["unsend"], !error.ok {
        (error.message.map { Text(verbatim: $0) } ?? Text("Couldn’t unsend")).font(theme.caption).foregroundStyle(theme.danger)
          .padding(.bottom, 4)
      }
      if let error = model.results["react"], !error.ok {
        (error.message.map { Text(verbatim: $0) } ?? Text("Couldn’t react")).font(theme.caption).foregroundStyle(theme.danger)
          .padding(.bottom, 4)
      }
      if let error = model.results["retry"], !error.ok {
        (error.message.map { Text(verbatim: $0) } ?? Text("Couldn’t send")).font(theme.caption).foregroundStyle(theme.danger)
          .padding(.bottom, 4)
      }
      if let refused = model.nudgeRefused, refused.handle == handle {
        Text(verbatim: refused.message).font(theme.caption).foregroundStyle(theme.danger)
          .padding(.bottom, 4)
      }
      if let error = model.results["send"], !error.ok {
        (error.message.map { Text(verbatim: $0) } ?? Text("Couldn’t send")).font(theme.caption).foregroundStyle(theme.danger)
          .padding(.bottom, 4)
      }
      Text("End-to-end encrypted").font(theme.font(10)).foregroundStyle(theme.tertiary).padding(.bottom, 8)
    }
  }

  // The field, the emoji picker and the nudge button.
  private func compose(_ title: String) -> some View {
    HStack(alignment: .bottom, spacing: 6) {
      TextField("Message \(title)", text: $draft, axis: .vertical)
        .textFieldStyle(.plain)
        .lineLimit(1...5)
        .focused($focused)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: theme.nested(10)).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: theme.nested(10)).strokeBorder(theme.border, lineWidth: theme.borderWidth))
        .onSubmit(send)
        .onAppear { focused = model.drawerFocused }
      EmojiButton(text: $draft) { focused = true }
      NudgeButton(title: title) { big in model.nudge(handle, big: big) }
    }
    .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)
  }

  // Who's in the group: anyone can add their friends, remove someone, or check a member's
  // safety number.
  private func members(_ group: GroupInfo) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text("Members").font(theme.bodyBold)
        Spacer()
        if group.active, group.members.count < 16 {
          let addable = model.friends.filter { !group.members.contains($0.handle) }
          if !addable.isEmpty {
            Menu("Add") {
              ForEach(addable) { friend in
                Button(friend.displayName) { model.addToGroup(group, friend.handle) }
              }
            }
            .menuStyle(.borderlessButton).fixedSize()
          }
        }
        Button("Done") { showingMembers = false }.buttonStyle(.hoverLink)
      }
      ForEach(group.members, id: \.self) { member in
        HStack(spacing: 6) {
          Text(verbatim: model.name(member)).font(theme.small)
          if model.friend(member)?.name != nil || member == model.me?.handle {
            Text(verbatim: "@\(member)").font(theme.caption).foregroundStyle(theme.tertiary)
          }
          Spacer()
          if member != model.me?.handle {
            Menu {
              Button("Safety Number") { showSafety(member) }
              if group.active {
                Button("Remove from Group…") { removeMember(group, member) }
              }
            } label: {
              Image(systemName: "ellipsis").font(theme.font(12)).foregroundStyle(theme.secondary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Actions for \(model.name(member))")
          }
        }
      }
      if let error = ["group.add", "group.remove", "group.leave", "group.rename"]
        .compactMap({ model.results[$0] }).first(where: { !$0.ok })
      {
        (error.message.map { Text(verbatim: $0) } ?? Text("Couldn’t change the group")).font(theme.caption)
          .foregroundStyle(theme.danger)
      }
    }
    .padding(.horizontal, 12).padding(.bottom, 10)
  }

  private func showSafety(_ member: String) {
    safetyOf = member
    showingSafety = true
    model.safety[member] = nil
    model.request("safety", ["handle": member])
  }

  // The same digits show on both Macs when nobody is in between; compared out loud, they
  // prove the chat is with this person.
  private func safetyNumber(_ member: String, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("Safety number").font(theme.bodyBold)
        Spacer()
        Button("Done") { showingSafety = false }.buttonStyle(.hoverLink)
      }
      if let number = model.safety[member] {
        Text(verbatim: Self.lines(number)).font(theme.font(15, bold: true).monospaced()).textSelection(.enabled)
          .fixedSize()
        Text("Compare it with \(name) in person or on a call. If both of you see the same digits, your messages are only readable by the two of you.")
          .font(theme.caption).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
      } else if let result = model.results["safety"], !result.ok {
        (result.message.map { Text(verbatim: $0) } ?? Text("Couldn’t get the safety number")).font(theme.caption).foregroundStyle(theme.danger)
      } else {
        Text("Working it out…").font(theme.caption).foregroundStyle(theme.secondary)
      }
    }
    .padding(.horizontal, 12).padding(.bottom, 10)
  }

  private func rename(_ group: GroupInfo) {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Rename the group")
    alert.informativeText = String(localized: "Everyone in the group sees the new name.")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    field.stringValue = group.name ?? ""
    field.placeholderString = model.title(group)
    alert.accessoryView = field
    alert.addButton(withTitle: String(localized: "Rename"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    model.renameGroup(group, field.stringValue)
  }

  private func leave(_ group: GroupInfo) {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Leave \(model.title(group))?")
    alert.informativeText = String(localized: "You’ll stop getting its messages. The chat stays on this Mac, and anyone in the group can add you again.")
    alert.addButton(withTitle: String(localized: "Leave"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    model.leaveGroup(group)
  }

  private func removeMember(_ group: GroupInfo, _ member: String) {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Remove \(model.name(member)) from the group?")
    alert.informativeText = String(localized: "They’ll stop getting its messages. Everyone in the group sees that you removed them.")
    alert.addButton(withTitle: String(localized: "Remove"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    model.removeFromGroup(group, member)
  }

  // Twelve groups of five, four to a line.
  static func lines(_ number: String) -> String {
    let groups = number.split(separator: " ")
    return stride(from: 0, to: groups.count, by: 4)
      .map { groups[$0..<min($0 + 4, groups.count)].joined(separator: " ") }
      .joined(separator: "\n")
  }

  private enum Action { case remove, block }

  private func confirm(_ action: Action, _ name: String) {
    NSApp.activate()
    let alert = NSAlert()
    switch action {
    case .remove:
      alert.messageText = String(localized: "Remove \(name) as a friend?")
      alert.informativeText = String(localized: "You’ll stop seeing each other’s activity and can’t message until one of you adds the other again. Your chat history stays on this Mac.")
      alert.addButton(withTitle: String(localized: "Remove"))
    case .block:
      alert.messageText = String(localized: "Block \(name)?")
      alert.informativeText = String(localized: "You’ll stop being friends, they can’t message you or find you, and anything they sent that you haven’t received is deleted. To them it looks as if you’re not on Margin. You can unblock in Settings → Privacy.")
      alert.addButton(withTitle: String(localized: "Block"))
    }
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    model.request(action == .remove ? "friend.remove" : "block", ["handle": handle])
  }

  private func report(_ name: String) {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Report \(name)?")
    alert.informativeText = String(localized: "Reports go to whoever runs Margin, with your handle and theirs and the reason you give. Messages stay encrypted and aren’t included.")
    let reason = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    reason.placeholderString = String(localized: "What happened (optional)")
    alert.accessoryView = reason
    alert.showsSuppressionButton = true
    alert.suppressionButton?.title = String(localized: "Also block \(name)")
    alert.addButton(withTitle: String(localized: "Report"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.window.initialFirstResponder = reason
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let text = String(reason.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
    model.request("report", ["handle": handle, "reason": text.isEmpty ? "No reason given" : text])
    if alert.suppressionButton?.state == .on { model.request("block", ["handle": handle]) }
  }

  // Once the chat holds the search result it was opened at: scrolled to the middle and
  // outlined for a moment, as in Messages.
  @discardableResult private func jump(_ proxy: ScrollViewProxy, in messages: [ChatMessage]) -> Bool {
    guard let id = model.jumpTo, messages.contains(where: { $0.id == id }) else { return false }
    model.jumpTo = nil
    // After the scroll view's own move to the bottom on appearing.
    DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
    found = id
    Task {
      try? await Task.sleep(for: .seconds(1.6))
      withAnimation(.easeOut(duration: 0.6)) { if found == id { found = nil } }
    }
    return true
  }

  private func send() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    switch text.lowercased() {
    case "/nudge": model.nudge(handle)
    case "/nudge!": model.nudge(handle, big: true)
    default: model.send(text, to: handle)
    }
    draft = ""
    focused = true
  }

  // An unsent message leaves a quiet line where it was, as in Messages; a nudge is one too.
  @ViewBuilder private func bubble(_ message: ChatMessage, sender: Bool) -> some View {
    if let event = message.event {
      Text(verbatim: Format.event(event, me: model.me?.handle, name: model.name))
        .font(theme.font(10.5)).foregroundStyle(theme.tertiary)
        .multilineTextAlignment(.center)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
    } else if message.unsent {
      let name = message.inGroup ? model.name(message.from ?? "") : model.friend(handle)?.displayName ?? handle
      Text(message.incoming ? "\(name) unsent a message" : "You unsent a message")
        .font(theme.font(10.5)).foregroundStyle(theme.tertiary)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
        .overlay {
          RoundedRectangle(cornerRadius: theme.controlRadius + 3)
            .strokeBorder(model.keyboardNav && model.cursor == message.id || found == message.id ? theme.accent : .clear, lineWidth: 1.5)
        }
        .contextMenu {
          Button("Delete…") { model.delete(message) }
        }
    } else if message.nudge {
      // A nudge is a line in the chat, as in MSN; one the server refused says so.
      HStack(spacing: 4) {
        Image(systemName: message.bigNudge ? "hand.wave.fill" : "hand.wave").font(theme.font(10))
        Text(verbatim: Format.nudge(message, name: message.inGroup ? model.name(message.from ?? "") : model.friend(handle)?.displayName ?? handle))
        if message.failed { Text("Not Delivered").foregroundStyle(theme.danger) }
      }
        .font(theme.font(10.5)).foregroundStyle(theme.tertiary)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
        .overlay {
          RoundedRectangle(cornerRadius: theme.controlRadius + 3)
            .strokeBorder(model.keyboardNav && model.cursor == message.id || found == message.id ? theme.accent : .clear, lineWidth: 1.5)
        }
        .contextMenu {
          Button("Delete…") { model.delete(message) }
        }
    } else {
      VStack(alignment: .leading, spacing: 2) {
        if sender {
          Text(verbatim: model.name(message.from ?? "")).font(theme.font(10.5, bold: true))
            .foregroundStyle(theme.secondary).padding(.leading, 4).padding(.top, 2)
        }
        sentBubble(message)
      }
    }
  }

  // "Sending…" on anything still waiting to leave this Mac; "Delivered" or "Read 2:14 PM"
  // under your latest message while it's the last in the chat, as in Messages. With read
  // receipts off, theirs show as delivered. A refused one says "Not Delivered", in red.
  private func status(_ message: ChatMessage) -> LocalizedStringResource? {
    if message.state == "queued" { return "Sending…" }
    if message.failed { return "Not Delivered" }
    guard !message.incoming, message.id == (model.conversations[handle] ?? []).last?.id else { return nil }
    // In a group: who has read it so far, until everyone in it has.
    if let group = model.group(handle), let readBy = message.readBy {
      let others = group.members.filter { $0 != model.me?.handle }
      if model.settings?.readReceipts ?? true, !readBy.isEmpty {
        return Set(others).isSubset(of: readBy) ? "Read by everyone" : "Read by \(readBy.count)"
      }
      return message.state == "delivered" || message.state == "read" ? "Delivered" : nil
    }
    switch message.state {
    case "read" where model.settings?.readReceipts ?? true:
      return "Read \(Format.readTime(message.readAt ?? message.sentAt, in: model.timeZone))"
    case "read", "delivered": return "Delivered"
    default: return nil
    }
  }

  // Picture, title, a line of detail and the site; the whole card opens the link, whose
  // address margind has checked is in the message.
  private func previewCard(_ preview: LinkPreview) -> some View {
    Button {
      if let url = URL(string: preview.url), url.scheme == "https" { NSWorkspace.shared.open(url) }
    } label: {
      HStack(alignment: .top, spacing: 8) {
        if let image = preview.image.flatMap(LinkPreviews.image) {
          Image(nsImage: image).resizable().scaledToFill()
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: theme.nested(10)))
        }
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: preview.title).font(theme.font(12, bold: true)).lineLimit(2)
          if let detail = preview.detail {
            Text(verbatim: detail).font(theme.caption).foregroundStyle(theme.secondary).lineLimit(2)
          }
          // The host the card really opens, not the name the sender's page gave itself.
          if let host = URL(string: preview.url)?.host() {
            Text(verbatim: host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
              .font(theme.font(10)).foregroundStyle(theme.tertiary).lineLimit(1)
          }
        }
        Spacer(minLength: 0)
      }
      .padding(8)
      .foregroundStyle(theme.text)
      .background(RoundedRectangle(cornerRadius: theme.bubbleRadius).fill(theme.surface))
      .overlay(RoundedRectangle(cornerRadius: theme.bubbleRadius).strokeBorder(theme.border, lineWidth: theme.borderWidth))
      .contentShape(Rectangle())
    }
    .buttonStyle(.hoverLift)
    .help(preview.url)
  }

  // Beside a refused message, as in Messages: Try Again or Delete.
  private func notDelivered(_ message: ChatMessage) -> some View {
    Menu {
      Button("Try Again") { model.tryAgain(message) }
      Button("Delete…") { model.delete(message) }
    } label: {
      Image(systemName: "exclamationmark.circle.fill").font(theme.font(14)).foregroundStyle(theme.danger)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel("Not Delivered")
    .transition(.blurReplace)
  }

  private func sentBubble(_ message: ChatMessage) -> some View {
    VStack(alignment: message.incoming ? .leading : .trailing, spacing: 2) {
      if let preview = message.preview { previewCard(preview) }
      HStack(spacing: 6) {
        if message.failed { notDelivered(message) }
        textBubble(message)
      }
      if let reactions = message.reactions, !reactions.isEmpty {
        ReactionChips(
          reactions: reactions, me: model.me?.handle, name: { model.name($0) },
          toggle: canReact(message) ? { model.react(message, $0) } : nil)
      }
      if let status = status(message) {
        Text(status).font(theme.font(10)).foregroundStyle(message.failed ? theme.danger : theme.tertiary)
          .id(message.state)
          .transition(.blurReplace)
          .help(message.readBy.map { ListFormatter.localizedString(byJoining: $0.map(model.name)) } ?? "")
      }
    }
    .animation(.smooth(duration: 0.2), value: message.state)
    .animation(.smooth(duration: 0.2), value: message.reactions)
    .frame(maxWidth: 190, alignment: message.incoming ? .leading : .trailing)
    .frame(maxWidth: .infinity, alignment: message.incoming ? .leading : .trailing)
  }

  // A friend's chat, or a group you're still in.
  private func canReact(_ message: ChatMessage) -> Bool {
    guard message.canReact else { return false }
    if let group = model.group(handle) { return group.active }
    return model.friend(handle) != nil
  }

  private func textBubble(_ message: ChatMessage) -> some View {
    Text(LinkPreviews.attributed(message.text))
      .tint(message.incoming ? theme.accent : theme.onAccent)
      .help(LinkPreviews.links(in: message.text).map(\.url.absoluteString).joined(separator: "\n"))
      .textSelection(.enabled)
      .padding(.horizontal, 11).padding(.vertical, 7)
      .foregroundStyle(message.incoming ? theme.text : theme.onAccent)
      .background(
        UnevenRoundedRectangle(
          topLeadingRadius: theme.bubbleRadius,
          bottomLeadingRadius: message.incoming ? min(4, theme.bubbleRadius) : theme.bubbleRadius,
          bottomTrailingRadius: message.incoming ? theme.bubbleRadius : min(4, theme.bubbleRadius),
          topTrailingRadius: theme.bubbleRadius
        )
        .fill(message.incoming ? theme.surface : theme.accent))
      .overlay {
        RoundedRectangle(cornerRadius: theme.bubbleRadius + 3)
          .strokeBorder(model.keyboardNav && model.cursor == message.id || found == message.id ? theme.accent : .clear, lineWidth: 1.5)
          .padding(-3)
      }
      .simultaneousGesture(
        TapGesture(count: 2).onEnded { if canReact(message) { model.react(message, Reactions.doubleClick) } })
      .popover(
        isPresented: Binding(get: { reactingTo == message.id }, set: { if !$0 { reactingTo = nil } }), arrowEdge: .top
      ) {
        EmojiGrid { emoji in
          EmojiGrid.used(emoji)
          model.react(message, emoji)
          reactingTo = nil
        }
      }
      .contextMenu {
        if canReact(message) {
          ReactMenu(
            mine: message.reactions?.first { $0.by == model.me?.handle }?.emoji,
            pick: { model.react(message, $0) }, more: { reactingTo = message.id })
          Divider()
        }
        Button("Copy") { model.copy(message) }
        if message.failed {
          Button("Try Again") { model.tryAgain(message) }
        }
        if message.canUndoSend {
          Button("Undo Send") { model.undoSend(message) }
        }
        Divider()
        Button("Delete…") { model.delete(message) }
      }
  }
}

// The wave beside a friend's message field. A click sends a nudge; held down, it grows, turns
// the accent colour once held long enough, and sends a very large nudge when let go. Let go
// outside it to send nothing. VoiceOver offers both as actions.
struct NudgeButton: View {
  let title: String
  let send: (_ big: Bool) -> Void
  @Environment(\.theme) private var theme
  @State private var pressedAt: Date?
  @State private var big = false
  @State private var hovering = false
  static let holdFor: TimeInterval = 0.6
  private static let size = CGSize(width: 24, height: 32)

  var body: some View {
    Image(systemName: big ? "hand.wave.fill" : "hand.wave").font(theme.font(14))
      .foregroundStyle(big ? theme.accent : theme.secondary)
      .scaleEffect(pressedAt == nil ? 1 : 1.5)
      .frame(width: Self.size.width, height: Self.size.height)
      .hoverFill(hovering, pressed: pressedAt != nil)
      .contentShape(Rectangle())
      .onHover { hovering = $0 }
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { _ in press() }
          .onEnded { value in release(inside: CGRect(origin: .zero, size: Self.size).contains(value.location)) }
      )
      .help("Nudge \(title), or hold for a very large nudge (or type /nudge)")
      .accessibilityElement()
      .accessibilityLabel("Nudge \(title)")
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { send(false) }
      .accessibilityAction(named: "Send a very large nudge") { send(true) }
  }

  private func press() {
    guard pressedAt == nil else { return }
    let at = Date.now
    withAnimation(.easeIn(duration: Self.holdFor)) { pressedAt = at }
    Task {
      try? await Task.sleep(for: .seconds(Self.holdFor))
      guard pressedAt == at else { return }
      withAnimation(.snappy(duration: 0.15)) { big = true }
    }
  }

  private func release(inside: Bool) {
    let wasBig = big
    withAnimation(.snappy(duration: 0.2)) {
      pressedAt = nil
      big = false
    }
    if inside { send(wasBig) }
  }
}
