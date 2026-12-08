import SwiftUI

// A smiley beside the message field that opens a grid of common emoji (Apple's, as the system
// draws them) and adds the one you click to the end of the message. Margin's own popover rather
// than macOS's Character Viewer: that runs as another app, so clicking in it would count as a
// click outside the drawer and close it before the emoji arrived. The last eight used come first.
struct EmojiButton: View {
  @Binding var text: String
  var onPick: () -> Void = {}
  @Environment(\.theme) private var theme
  @State private var open = false

  var body: some View {
    Button {
      open.toggle()
    } label: {
      Image(systemName: open ? "face.smiling.inverse" : "face.smiling").font(theme.font(15))
        .foregroundStyle(open ? theme.accent : theme.secondary)
        .frame(width: 24, height: 32).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("Emoji")
    .accessibilityLabel("Emoji")
    .popover(isPresented: $open, arrowEdge: .top) {
      EmojiGrid { emoji in
        text += emoji
        EmojiGrid.used(emoji)
        onPick()
      }
    }
  }
}

struct EmojiGrid: View {
  var pick: (String) -> Void
  @State private var recent = EmojiGrid.recent()

  static let groups: [(title: LocalizedStringResource, emoji: [String])] = [
    ("Smileys", Array("😀😃😄😁😆😅😂🤣🙂😉😊😇🥰😍🤩😘😋😜🤪😎🤓🧐🤔🤨😐🙄😏😴🥱😮😯😲🥳🤯😳🥺😢😭😤😡🤬😱😬🤗🫡🤫🤭🫠😵‍💫💀👻🤖").map(String.init)),
    ("Gestures", Array("👍👎👏🙌🙏🤝👋✌️🤞🫶👌🤌💪👀🧠🫵☝️👉👈").map(String.init)),
    ("Hearts", Array("❤️🧡💛💚💙💜🖤🤍💔❤️‍🔥💯✨⭐️🌟🔥💥").map(String.init)),
    ("Things", Array("🚀💻⌨️🖥️📱☕️🍕🍺🎉🎊🏆✅❌⚠️🐛🔧⚙️📦🧪📈💡⏰🎧🎮🌙☀️🌈").map(String.init)),
  ]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        if !recent.isEmpty { section("Recent", recent) }
        ForEach(Array(Self.groups.enumerated()), id: \.offset) { _, group in
          section(group.title, group.emoji)
        }
      }
      .padding(10)
    }
    .frame(width: 268, height: 300)
  }

  private func section(_ title: LocalizedStringResource, _ emoji: [String]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).textCase(.uppercase)
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 3), count: 8), spacing: 3) {
        ForEach(emoji, id: \.self) { item in
          Button {
            pick(item)
            recent = Self.recent()
          } label: {
            Text(verbatim: item).font(.system(size: 20)).frame(width: 28, height: 28).contentShape(Rectangle())
          }
          .buttonStyle(EmojiCell())
          .accessibilityLabel(Text(verbatim: item))
        }
      }
    }
  }

  private static let key = "recentEmoji"

  static func recent() -> [String] {
    UserDefaults.standard.stringArray(forKey: key) ?? []
  }

  static func used(_ emoji: String) {
    var list = recent().filter { $0 != emoji }
    list.insert(emoji, at: 0)
    UserDefaults.standard.set(Array(list.prefix(8)), forKey: key)
  }
}

// A cell that lights up under the pointer, like the Character Viewer's.
private struct EmojiCell: ButtonStyle {
  @State private var hovering = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(configuration.isPressed ? 0.15 : hovering ? 0.08 : 0)))
      .onHover { hovering = $0 }
  }
}
