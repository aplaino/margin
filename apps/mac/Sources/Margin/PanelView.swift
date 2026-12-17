import SwiftUI

struct PanelView: View {
  var onClose: () -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var meHover = false

  var body: some View {
    VStack(spacing: 0) {
      if model.misplaced {
        VStack(alignment: .leading, spacing: 6) {
          Text("Move Margin to Applications").font(theme.bodyBold)
          Text("It’s running from outside Applications, so it can’t update itself and can’t connect your tools.")
            .font(theme.caption).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
          Button("Move to Applications") {
            do { try Mover.moveToApplications() } catch { model.moveError = error.localizedDescription }
          }
          .buttonStyle(.hoverLink)
          if let error = model.moveError {
            Text(error).font(theme.caption).foregroundStyle(theme.danger).fixedSize(horizontal: false, vertical: true)
            Button("Show Margin and Applications in Finder") { Mover.showForDragging() }.buttonStyle(.hoverLink)
              .font(theme.caption)
          }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
      }
      if !model.daemonUp {
        StateView(
          title: "Margin isn’t running in the background",
          text: "Your friends and messages will appear once it’s back. It restarts automatically.")
      } else if model.me?.connection == "update-required" {
        StateView(title: "Margin needs an update", text: "This version can’t talk to the server any more.")
        if model.updates.enabled {
          Button("Update now") { model.updates.checkNow() }.buttonStyle(.hoverLink).padding(.horizontal, 20)
        }
      } else if model.needsSetup {
        SetupView()
      } else if model.showGuide {
        GuideView(onDone: { model.showGuide = false })
      } else if model.showWhatsNew {
        WhatsNewView(highlights: model.whatsNewHighlights, releases: model.whatsNewReleases) { model.whatsNewSeen() }
      } else if model.showThemeEditor {
        CustomThemeView()
      } else if let handle = model.chatWith {
        ChatView(handle: handle)
      } else if let handle = model.profileOf {
        ProfileView(handle: handle)
      } else {
        header
        Divider().overlay(theme.divider)
        if let version = model.updateReady {
          UpdateReadyBar(version: version, ready: true)
        } else if let version = model.updateFound {
          UpdateReadyBar(version: version, ready: false)
        }
        if model.me?.connection == "offline" || model.me?.connection == "connecting" {
          Text("Offline · reconnecting").font(theme.caption).foregroundStyle(theme.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 6).background(theme.surface)
        }
        if model.askAboutErrors, model.prefs.crashReports == "ask" { WaitingErrorsView() }
        Group {
          switch model.tab {
          case .friends: FriendsView()
          case .chats: ChatsView()
          case .global: GlobalView()
          case .add: AddView()
          case .settings: SettingsView(onQuit: { NSApp.terminate(nil) })
          }
        }
        .onPreferenceChange(Controls.self) { controls in
          MainActor.assumeIsolated { model.controls = controls }
        }
      }
    }
    .frame(width: theme.panelWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    // No scroll bars on any page, even with "Always" in System Settings; the edge fades show
    // there's more.
    .scrollIndicators(.never)
    .font(theme.body)
    .foregroundStyle(theme.text)
    .themeSurface(shape, theme)
    .clipShape(shape)
  }

  private var shape: UnevenRoundedRectangle {
    // Flush with the menu bar above it, or with the screen edge beside it.
    if model.atTop { return UnevenRoundedRectangle(bottomLeadingRadius: theme.radius, bottomTrailingRadius: theme.radius) }
    return model.prefs.edge == "left"
      ? UnevenRoundedRectangle(bottomTrailingRadius: theme.radius, topTrailingRadius: theme.radius)
      : UnevenRoundedRectangle(topLeadingRadius: theme.radius, bottomLeadingRadius: theme.radius)
  }

  // You, at the top: your picture, all-time token total and handle, one button to your profile
  // as friends see it. The number wraps rather than being cut off in a long notation.
  private var header: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let handle = model.me?.handle {
        Button {
          model.openProfile(handle)
        } label: {
          HStack(spacing: 10) {
            AvatarWithDot(
              handle: handle, name: model.me?.name ?? handle,
              status: model.settings?.invisible == true ? "offline" : (model.me?.presence?.status ?? "online"),
              size: 30)
            VStack(alignment: .leading, spacing: 1) {
              HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(model.prefs.tokenTotal(model.me?.tokens)).font(theme.bodyBold).monospacedDigit()
                  .fixedSize(horizontal: false, vertical: true)
                  .contentTransition(.numericText(value: model.me?.tokens ?? 0))
                  .animation(.smooth, value: model.me?.tokens)
                // Another unit or notation can run long, so only the default keeps the word.
                if model.prefs.defaultTokenFormat {
                  Text("tokens").font(theme.caption).foregroundStyle(theme.tertiary)
                }
              }
              Text(verbatim: "@\(handle)").font(theme.caption).foregroundStyle(theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(theme.font(10, bold: true))
              .foregroundStyle(meHover ? theme.secondary : theme.tertiary)
          }
          .padding(.horizontal, 6).padding(.vertical, 4)
          .background(RoundedRectangle(cornerRadius: theme.nested(10)).fill(meHover ? theme.hover : .clear))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { meHover = $0 }
        .help("View your profile")
        .accessibilityLabel("Your profile, @\(handle), \(model.prefs.tokenTotal(model.me?.tokens)) tokens")
        .padding(.horizontal, -6)
      }
      // Equal tabs, each a symbol over a short label; counts are badges on the symbol, so
      // nothing gets cut off however many there are or however long a language's words.
      HStack(spacing: 0) {
        ForEach(model.tabs, id: \.self) { tab in
          tabButton(tab)
        }
      }
      .padding(.horizontal, -8)
    }
    .padding(.horizontal, 16)
    .padding(.top, 12).padding(.bottom, 6)
  }

  private func tabButton(_ value: Tab) -> some View {
    let selected = model.tab == value
    let (title, symbol, filled, count): (LocalizedStringResource, String, String, Int) =
      switch value {
      case .friends: ("Friends", "person.2", "person.2.fill", 0)
      case .chats: ("Chats", "bubble.left.and.bubble.right", "bubble.left.and.bubble.right.fill", model.unreadTotal)
      case .global: ("Global", "globe", "globe", 0)
      case .add: ("Add", "person.badge.plus", "person.badge.plus.fill", model.requests.incoming.count)
      case .settings: ("Settings", "gearshape", "gearshape.fill", 0)
      }
    return Button {
      model.showTab(value)
    } label: {
      VStack(spacing: 3) {
        Image(systemName: selected ? filled : symbol)
          .font(theme.font(14))
          .frame(height: 18)
          .overlay(alignment: .topTrailing) {
            if count > 0 {
              Text(verbatim: count > 99 ? "99+" : "\(count)")
                .font(theme.font(9, bold: true)).monospacedDigit()
                .foregroundStyle(theme.onUnread)
                .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                .background(Capsule().fill(theme.unread))
                .fixedSize()
                .offset(x: 10, y: -6)
            }
          }
        Text(title).font(theme.font(10, bold: selected))
          .lineLimit(1).minimumScaleFactor(0.6)
      }
      .foregroundStyle(selected ? theme.accent : theme.secondary)
      .frame(maxWidth: .infinity).padding(.vertical, 5)
      .background(RoundedRectangle(cornerRadius: theme.nested(10)).fill(selected ? theme.accent.opacity(0.12) : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.hoverFill)
    .accessibilityLabel(count > 0 ? Text("\(String(localized: title)), \(count) new") : Text(title))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

}

// Errors Margin got past, asked about with the same choices as after a crash. Show lists
// exactly what would be sent.
struct WaitingErrorsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var showing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Something went wrong in the background").font(theme.bodyBold)
      Text(
        "Send a report so it can be fixed? It has the app and macOS versions, what went wrong and recent background log lines. Paths, names, repos and messages are removed first; it never includes your code, prompts or chats."
      )
      .font(theme.caption).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 12) {
        Button("Send Report") { model.answerWaitingErrors(send: true) }
        Button("Don’t Send") { model.answerWaitingErrors(send: false) }
        Spacer()
        Button(showing ? "Hide" : "Show") {
          showing.toggle()
          if showing { model.request("reports.list") }
        }
      }
      .buttonStyle(.hoverLink)
      Button("Always send reports") { model.answerWaitingErrors(send: true, always: true) }.buttonStyle(.hoverLink)
      if showing, let reports = model.waitingReports {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(reports.indices, id: \.self) { i in
              let report = reports[i]
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: report.what).font(theme.small).fontWeight(.semibold)
                Text(verbatim: "\(report.kind) · \(report.version) · \(report.os)").font(theme.caption)
                  .foregroundStyle(theme.tertiary)
                Text(verbatim: report.detail).font(theme.mono).foregroundStyle(theme.secondary)
              }
            }
          }
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8)
        }
        .frame(maxHeight: 220)
        .edgeFade(8)
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(theme.surface)
  }
}

struct StateView: View {
  var title: LocalizedStringResource
  var text: LocalizedStringResource
  @Environment(\.theme) private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      PresenceDot(.offline, size: 9)
      Text(title).font(theme.title)
      Text(text).font(theme.small).foregroundStyle(theme.secondary)
      Spacer()
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SectionLabel: View {
  var text: LocalizedStringResource
  @Environment(\.theme) private var theme
  init(_ text: LocalizedStringResource) { self.text = text }
  var body: some View {
    // textCase follows the language, so Greek capitals drop their accents.
    Text(text).textCase(.uppercase).font(theme.section).kerning(0.6).foregroundStyle(theme.tertiary)
  }
}
