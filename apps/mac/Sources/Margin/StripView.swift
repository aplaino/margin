import SwiftUI

// The always-visible strip: a dot per online friend (● in a tool, ◐ idle) up to the chosen
// number (Settings → Placement → Dots) and then +N, in one column or a cluster of two (twice
// as wide, half as tall), and the unread count. A friend with a message waiting has a ring
// round their dot. A new message pulses it three times. With nobody online and nothing
// unread it fades to a hairline at the screen edge, back to full while the pointer is on it.
struct StripView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @State private var glow = false

  var body: some View {
    let online = model.onlineFriends
    let connected = model.me?.connection == "online"
    // Only when hovering opens Margin: a faded strip is found by pointing at the edge, and
    // with hover off it has to be seen to be clicked.
    let quiet =
      model.prefs.fadeWhenQuiet && model.prefs.openOnHover && model.signedIn && online.isEmpty
      && model.unreadTotal == 0 && !model.stripHovered
    VStack(spacing: theme.stripSpacing) {
      if !model.signedIn {
        PresenceDot(.offline, size: theme.dot)
      } else {
        let limit = model.prefs.stripDots
        let shown = model.dotFriends(limit: limit)
        Group {
          if model.prefs.dotCluster && shown.count > 1 {
            VStack(spacing: theme.stripSpacing - 2) {
              ForEach(Array(stride(from: 0, to: shown.count, by: 2)), id: \.self) { start in
                HStack(spacing: 1) {
                  ForEach(shown[start..<min(start + 2, shown.count)]) { dot($0) }
                }
              }
            }
          } else {
            VStack(spacing: theme.stripSpacing - 3) { ForEach(shown) { dot($0) } }
          }
        }
        .opacity(connected ? 1 : 0.35)
        if online.count > limit {
          Text("+\(online.count - limit)").font(theme.font(6.5, bold: true))
            .foregroundStyle(theme.secondary).fixedSize().frame(height: theme.stripLabel)
        }
        // Stays a filled badge until read.
        if model.showsUnreadCount(shown: model.dotFriends(limit: model.prefs.stripDots)) {
          Text(model.unreadTotal > 9 ? "9+" : "\(model.unreadTotal)").font(theme.font(6.5, bold: true))
            .foregroundStyle(theme.onUnread).fixedSize()
            .frame(width: 8, height: theme.stripLabel)
            .background(Capsule().fill(theme.unread))
        }
      }
    }
    .padding(.vertical, theme.stripPadding)
    .frame(width: quiet ? 3 : width)
    .frame(minHeight: 32)
    .themeSurface(shape, theme)
    .opacity(quiet ? 0.25 : 1)
    .frame(width: width, alignment: model.prefs.edge == "left" ? .leading : .trailing)
    .animation(.easeOut(duration: 0.2), value: quiet)
    .shadow(color: theme.unread.opacity(glow ? 0.9 : 0), radius: glow ? 6 : 0)
    // Three pulses for a new message.
    .onChange(of: model.pulse) {
      for beat in 0..<3 {
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(beat) * 0.5) {
          withAnimation(.easeOut(duration: 0.18)) { glow = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(beat) * 0.5 + 0.25) {
          withAnimation(.easeIn(duration: 0.2)) { glow = false }
        }
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Margin: \(online.count) friends online, \(model.unreadTotal) unread")
    .accessibilityAddTraits(.isButton)
  }

  private var shape: UnevenRoundedRectangle {
    model.prefs.edge == "left"
      ? UnevenRoundedRectangle(bottomTrailingRadius: theme.stripRadius, topTrailingRadius: theme.stripRadius)
      : UnevenRoundedRectangle(topLeadingRadius: theme.stripRadius, bottomLeadingRadius: theme.stripRadius)
  }

  // Twice as wide for a cluster of two columns.
  private var width: CGFloat {
    model.prefs.dotCluster && model.onlineFriends.count > 1 ? theme.stripWidth * 2 : theme.stripWidth
  }

  private func dot(_ friend: Friend) -> some View {
    FriendDot(status: friend.presence.status, size: theme.dot, ringed: model.ringed(friend))
  }
}
