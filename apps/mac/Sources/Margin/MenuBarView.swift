import SwiftUI

// The strip laid out for the menu bar: a dot per online friend (● in a tool, ◐ idle), up to
// the chosen number (Settings → Placement → Dots) and then +N, in a line or a cluster of two
// rows, which fits in the menu bar's height at half the width. A friend with a message waiting
// has a ring round their dot; the unread count shows too, or only when a ring can't say it.
// With nobody online it shows one dim dot so it's still there to click. It's drawn into the menu
// bar item's image (macOS 26 hosts menu bar items in another process, where views inside them
// get clipped and miss clicks), so a pulse is drawn again with and without the glow.
struct MenuBarView: View {
  // 0 to 1, how bright the new-message glow is in this frame.
  var glow: Double = 0
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    let online = model.onlineFriends
    let limit = model.prefs.menuBarDots
    let shown = model.dotFriends(limit: limit)
    let connected = model.me?.connection == "online"
    let cluster = model.prefs.dotCluster && shown.count > 1
    HStack(spacing: 3) {
      if !model.signedIn {
        Circle().strokeBorder(.primary.opacity(0.6), lineWidth: 1).frame(width: 7, height: 7)
      } else if online.isEmpty {
        Circle().fill(.primary.opacity(0.3)).frame(width: 7, height: 7)
      } else {
        Group {
          if cluster {
            let columns = (shown.count + 1) / 2
            VStack(alignment: .leading, spacing: 1) {
              row(Array(shown.prefix(columns)), size: 5)
              row(Array(shown.dropFirst(columns)), size: 5)
            }
          } else {
            row(shown, size: theme.rowDot)
          }
        }
        .opacity(connected ? 1 : 0.35)
        if online.count > limit {
          Text("+\(online.count - limit)").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.primary).fixedSize()
        }
      }
      if model.signedIn, model.showsUnreadCount(shown: shown) {
        Text(model.unreadTotal > 9 ? "9+" : "\(model.unreadTotal)").font(.system(size: 9, weight: .bold))
          .foregroundStyle(theme.onUnread).fixedSize()
          .padding(.horizontal, 4).frame(minWidth: 14, minHeight: 14)
          .background(Capsule().fill(theme.unread))
      }
    }
    .padding(.horizontal, 3)
    .frame(height: 18)
    .shadow(color: theme.unread.opacity(0.9 * glow), radius: 4 * glow)
  }

  private func row(_ friends: [Friend], size: CGFloat) -> some View {
    HStack(spacing: 1) {
      ForEach(friends) { friend in
        FriendDot(status: friend.presence.status, size: size, ringed: model.ringed(friend))
      }
    }
  }
}
