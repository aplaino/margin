import SwiftUI

// A smiley beside the message field that opens Apple's emoji (as the system draws them) in nine
// groups, with a row to jump between them and a search by name, and adds the one you click to
// the end of the message. Margin's own popover rather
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
    .buttonStyle(.hoverFill)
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
  @State private var search = ""

  struct Group {
    var title: LocalizedStringResource
    var icon: String
    var emoji: [String]
  }

  private static func list(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

  static let groups: [Group] = [
    Group(title: "Smileys", icon: "😀", emoji: list("""
      😀 😃 😄 😁 😆 😅 😂 🤣 🥲 🥹 ☺️ 😊 😇 🙂 🙃 😉 😌 😍 🥰 😘 😗 😙 😚 😋 😛 😝 😜 🤪 🤨 🧐 🤓 😎 🥸 🤩 🥳 🙂‍↕️ \
      😏 😒 🙂‍↔️ 😞 😔 😟 😕 🙁 ☹️ 😣 😖 😫 😩 🥺 😢 😭 😮‍💨 😤 😠 😡 🤬 🤯 😳 🥵 🥶 😱 😨 😰 😥 😓 🫣 🤗 🫡 🤔 \
      🫢 🤭 🤫 🤥 😶 😶‍🌫️ 😐 😑 😬 🫨 🫠 🙄 😯 😦 😧 😮 😲 🥱 😴 🤤 😪 😵 😵‍💫 🫥 🤐 🥴 🤢 🤮 🤧 😷 🤒 🤕 🤑 \
      🤠 😈 👿 👹 👺 🤡 💩 👻 💀 ☠️ 👽 👾 🤖 🎃 😺 😸 😹 😻 😼 😽 🙀 😿 😾 🙈 🙉 🙊
      """)),
    Group(title: "People", icon: "👋", emoji: list("""
      👋 🤚 🖐️ ✋ 🖖 🫱 🫲 🫳 🫴 🫷 🫸 👌 🤌 🤏 ✌️ 🤞 🫰 🤟 🤘 🤙 👈 👉 👆 🖕 👇 ☝️ 🫵 👍 👎 ✊ 👊 🤛 🤜 👏 \
      🙌 🫶 👐 🤲 🤝 🙏 ✍️ 💅 🤳 💪 🦾 🦵 🦶 👂 👃 🧠 🫀 🫁 🦷 🦴 👀 👁️ 👅 👄 🫦 👶 🧒 👦 👧 🧑 👱 👨 🧔 👩 🧓 \
      👴 👵 🙍 🙎 🙅 🙆 💁 🙋 🧏 🙇 🤦 🤷 🧑‍💻 👨‍💻 👩‍💻 🧑‍🔬 🧑‍🎨 🧑‍🚀 🧑‍🍳 🧑‍🏫 🧑‍🎓 🕵️ 💂 🥷 👷 🤴 👸 🦸 🦹 🧙 🧚 🧛 \
      🧜 🧝 🧞 🧟 💆 💇 🚶 🧍 🧎 🏃 💃 🕺 👯 🧖 🧗 🤺 🏇 🏂 🏌️ 🏄 🚣 🏊 ⛹️ 🏋️ 🚴 🚵 🤸 🤼 🤽 🤾 🤹 🧘 🛀 🛌 \
      👭 👫 👬 💏 💑 👪 🗣️ 👤 👥 🫂 👣
      """)),
    Group(title: "Animals & Nature", icon: "🐶", emoji: list("""
      🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐻‍❄️ 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🐔 🐧 🐦 🐤 🐣 🐥 🦆 🦅 🦉 🦇 🐺 🐗 🐴 🦄 🐝 🪱 🐛 🦋 \
      🐌 🐞 🐜 🪰 🪲 🪳 🦟 🦗 🕷️ 🦂 🐢 🐍 🦎 🦖 🦕 🐙 🦑 🦐 🦞 🦀 🐡 🐠 🐟 🐬 🐳 🐋 🦈 🦭 🐊 🐅 🐆 🦓 🦍 🦧 \
      🦣 🐘 🦛 🦏 🐪 🐫 🦒 🦘 🦬 🐃 🐂 🐄 🐎 🐖 🐏 🐑 🦙 🐐 🦌 🐕 🐩 🦮 🐈 🐈‍⬛ 🪶 🐓 🦃 🦤 🦚 🦜 🦢 🦩 🕊️ 🐇 \
      🦝 🦨 🦡 🦫 🦦 🦥 🐁 🐀 🐿️ 🦔 🐾 🐉 🐲 🌵 🎄 🌲 🌳 🌴 🪵 🌱 🌿 ☘️ 🍀 🎍 🪴 🎋 🍃 🍂 🍁 🍄 🐚 🪨 🌾 💐 \
      🌷 🌹 🥀 🪷 🌺 🌸 🌼 🌻 🌞 🌝 🌛 🌜 🌚 🌕 🌖 🌗 🌘 🌑 🌒 🌓 🌔 🌙 🌎 🌍 🌏 🪐 💫 ⭐️ 🌟 ✨ ⚡️ ☄️ 💥 🔥 \
      🌪️ 🌈 ☀️ 🌤️ ⛅️ 🌥️ ☁️ 🌦️ 🌧️ ⛈️ 🌩️ 🌨️ ❄️ ☃️ ⛄️ 🌬️ 💨 💧 💦 🫧 ☔️ ☂️ 🌊 🌫️
      """)),
    Group(title: "Food & Drink", icon: "🍕", emoji: list("""
      🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🫐 🍈 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🍆 🥑 🥦 🥬 🥒 🌶️ 🫑 🌽 🥕 🫒 🧄 🧅 🥔 🍠 🫘 🥐 \
      🥯 🍞 🥖 🥨 🧀 🥚 🍳 🧈 🥞 🧇 🥓 🥩 🍗 🍖 🦴 🌭 🍔 🍟 🍕 🫓 🥪 🥙 🧆 🌮 🌯 🫔 🥗 🥘 🫕 🥫 🍝 🍜 🍲 🍛 \
      🍣 🍱 🥟 🦪 🍤 🍙 🍚 🍘 🍥 🥠 🥮 🍢 🍡 🍧 🍨 🍦 🥧 🧁 🍰 🎂 🍮 🍭 🍬 🍫 🍿 🍩 🍪 🌰 🥜 🍯 🥛 🍼 🫖 ☕️ \
      🍵 🧃 🥤 🧋 🍶 🍺 🍻 🥂 🍷 🥃 🍸 🍹 🧉 🍾 🧊 🥄 🍴 🍽️ 🥣 🥡 🥢 🧂
      """)),
    Group(title: "Activities", icon: "⚽️", emoji: list("""
      ⚽️ 🏀 🏈 ⚾️ 🥎 🎾 🏐 🏉 🥏 🎱 🪀 🏓 🏸 🏒 🏑 🥍 🏏 🪃 🥅 ⛳️ 🪁 🏹 🎣 🤿 🥊 🥋 🎽 🛹 🛼 🛷 ⛸️ 🥌 🎿 ⛷️ \
      🏂 🪂 🏆 🥇 🥈 🥉 🏅 🎖️ 🏵️ 🎗️ 🎫 🎟️ 🎪 🎭 🩰 🎨 🎬 🎤 🎧 🎼 🎹 🥁 🪘 🎷 🎺 🪗 🎸 🪕 🎻 🎲 ♟️ 🎯 🎳 🎮 \
      🎰 🧩 🎉 🎊 🎈 🎁 🎀 🪅 🪩
      """)),
    Group(title: "Travel & Places", icon: "🚀", emoji: list("""
      🚗 🚕 🚙 🚌 🚎 🏎️ 🚓 🚑 🚒 🚐 🛻 🚚 🚛 🚜 🦯 🦽 🦼 🛴 🚲 🛵 🏍️ 🛺 🚨 🚔 🚍 🚘 🚖 🚡 🚠 🚟 🚃 🚋 🚞 🚝 \
      🚄 🚅 🚈 🚂 🚆 🚇 🚊 🚉 ✈️ 🛫 🛬 🛩️ 💺 🛰️ 🚀 🛸 🚁 🛶 ⛵️ 🚤 🛥️ 🛳️ ⛴️ 🚢 ⚓️ 🪝 ⛽️ 🚧 🚦 🚥 🚏 🗺️ 🗿 🗽 \
      🗼 🏰 🏯 🏟️ 🎡 🎢 🎠 ⛲️ ⛱️ 🏖️ 🏝️ 🏜️ 🌋 ⛰️ 🏔️ 🗻 🏕️ ⛺️ 🛖 🏠 🏡 🏘️ 🏚️ 🏗️ 🏭 🏢 🏬 🏣 🏤 🏥 🏦 🏨 🏪 🏫 \
      🏩 💒 🏛️ ⛪️ 🕌 🕍 🛕 🕋 ⛩️ 🛤️ 🛣️ 🗾 🎑 🏞️ 🌅 🌄 🌠 🎇 🎆 🌇 🌆 🏙️ 🌃 🌌 🌉 🌁
      """)),
    Group(title: "Objects", icon: "💡", emoji: list("""
      ⌚️ 📱 📲 💻 ⌨️ 🖥️ 🖨️ 🖱️ 🖲️ 🕹️ 🗜️ 💽 💾 💿 📀 📼 📷 📸 📹 🎥 📽️ 🎞️ 📞 ☎️ 📟 📠 📺 📻 🎙️ 🎚️ 🎛️ 🧭 ⏱️ ⏲️ \
      ⏰ 🕰️ ⌛️ ⏳ 📡 🔋 🪫 🔌 💡 🔦 🕯️ 🪔 🧯 🛢️ 💸 💵 💴 💶 💷 🪙 💰 💳 💎 ⚖️ 🪜 🧰 🪛 🔧 🔨 ⚒️ 🛠️ ⛏️ 🪚 🔩 \
      ⚙️ 🪤 🧱 ⛓️ 🧲 🔫 💣 🧨 🪓 🔪 🗡️ ⚔️ 🛡️ 🚬 ⚰️ 🪦 ⚱️ 🏺 🔮 📿 🧿 🪬 💈 ⚗️ 🔭 🔬 🕳️ 🩹 🩺 🩻 💊 💉 🩸 🧬 \
      🦠 🧫 🧪 🌡️ 🧹 🪠 🧺 🧻 🚽 🚰 🚿 🛁 🧼 🪥 🪒 🧽 🪣 🧴 🛎️ 🔑 🗝️ 🚪 🪑 🛋️ 🛏️ 🧸 🪆 🖼️ 🪞 🪟 🛍️ 🛒 🎁 🎈 \
      ✉️ 📩 📨 📧 💌 📥 📤 📦 🏷️ 🪧 📪 📫 📬 📭 📮 📯 📜 📃 📄 📑 🧾 📊 📈 📉 🗒️ 🗓️ 📆 📅 🗑️ 📇 🗃️ 🗳️ 🗄️ 📋 \
      📁 📂 🗂️ 🗞️ 📰 📓 📔 📒 📕 📗 📘 📙 📚 📖 🔖 🧷 🔗 📎 🖇️ 📐 📏 🧮 📌 📍 ✂️ 🖊️ 🖋️ ✒️ 🖌️ 🖍️ 📝 ✏️ 🔍 🔎 \
      🔏 🔐 🔒 🔓
      """)),
    Group(title: "Symbols", icon: "❤️", emoji: list("""
      ❤️ 🩷 🧡 💛 💚 💙 🩵 💜 🖤 🩶 🤍 🤎 💔 ❤️‍🔥 ❤️‍🩹 ❣️ 💕 💞 💓 💗 💖 💘 💝 💟 ☮️ ✝️ ☪️ 🕉️ ☸️ ✡️ 🔯 🕎 ☯️ ☦️ \
      🛐 ⛎ ♈️ ♉️ ♊️ ♋️ ♌️ ♍️ ♎️ ♏️ ♐️ ♑️ ♒️ ♓️ 🆔 ⚛️ ☢️ ☣️ 📴 📳 ✴️ 🆚 💮 🉐 ㊙️ ㊗️ 🅰️ 🅱️ 🆎 🆑 🅾️ 🆘 ❌ ⭕️ \
      🛑 ⛔️ 📛 🚫 💯 💢 ♨️ 🚷 🚯 🚳 🚱 🔞 📵 🚭 ❗️ ❕ ❓ ❔ ‼️ ⁉️ 🔅 🔆 〽️ ⚠️ 🚸 🔱 ⚜️ 🔰 ♻️ ✅ 💹 ❇️ ✳️ ❎ \
      🌐 💠 Ⓜ️ 🌀 💤 🏧 🚾 ♿️ 🅿️ 🛗 🚰 🚹 🚺 🚼 ⚧️ 🚻 🚮 🎦 📶 🈁 🔣 ℹ️ 🔤 🔡 🔠 🆖 🆗 🆙 🆒 🆕 🆓 0️⃣ 1️⃣ 2️⃣ \
      3️⃣ 4️⃣ 5️⃣ 6️⃣ 7️⃣ 8️⃣ 9️⃣ 🔟 🔢 #️⃣ *️⃣ ⏏️ ▶️ ⏸️ ⏯️ ⏹️ ⏺️ ⏭️ ⏮️ ⏩ ⏪ ⏫ ⏬ ◀️ 🔼 🔽 ➡️ ⬅️ ⬆️ ⬇️ ↗️ ↘️ ↙️ ↖️ \
      ↕️ ↔️ ↪️ ↩️ ⤴️ ⤵️ 🔀 🔁 🔂 🔄 🔃 🎵 🎶 ➕ ➖ ➗ ✖️ 🟰 ♾️ 💲 💱 ™️ ©️ ®️ 〰️ ➰ ➿ 🔚 🔙 🔛 🔝 🔜 ✔️ ☑️ \
      🔘 🔴 🟠 🟡 🟢 🔵 🟣 ⚫️ ⚪️ 🟤 🔺 🔻 🔸 🔹 🔶 🔷 🔳 🔲 ▪️ ▫️ ◾️ ◽️ ◼️ ◻️ 🟥 🟧 🟨 🟩 🟦 🟪 ⬛️ ⬜️ 🟫 🔈 \
      🔇 🔉 🔊 🔔 🔕 📣 📢 💬 💭 🗯️ ♠️ ♣️ ♥️ ♦️ 🃏 🎴 🀄️ 🕐 🕑 🕒 🕓 🕔 🕕 🕖 🕗 🕘 🕙 🕚 🕛
      """)),
    Group(title: "Flags", icon: "🏳️", emoji: list("""
      🏳️ 🏴 🏁 🚩 🏳️‍🌈 🏳️‍⚧️ 🏴‍☠️ 🇺🇳 🇪🇺 🇺🇸 🇨🇦 🇲🇽 🇧🇷 🇦🇷 🇨🇱 🇨🇴 🇵🇪 🇬🇧 🇮🇪 🇫🇷 🇩🇪 🇪🇸 🇵🇹 🇮🇹 🇳🇱 🇧🇪 🇨🇭 🇦🇹 \
      🇸🇪 🇳🇴 🇩🇰 🇫🇮 🇮🇸 🇵🇱 🇨🇿 🇺🇦 🇬🇷 🇹🇷 🇮🇱 🇪🇬 🇳🇬 🇰🇪 🇿🇦 🇮🇳 🇵🇰 🇧🇩 🇨🇳 🇭🇰 🇹🇼 🇯🇵 🇰🇷 🇻🇳 🇹🇭 🇵🇭 🇮🇩 🇲🇾 \
      🇸🇬 🇦🇺 🇳🇿
      """)),
  ]

  // Search by the names macOS gives emoji ("rocket", "pizza", "thumbs up").
  private var found: [String] {
    let words = search.lowercased().split(separator: " ")
    guard !words.isEmpty else { return [] }
    var seen = Set<String>()
    return Self.groups.flatMap(\.emoji).filter { emoji in
      let name = emoji.unicodeScalars.compactMap { $0.properties.name?.lowercased() }.joined(separator: " ")
      return words.allSatisfy { name.contains($0) } && seen.insert(emoji).inserted
    }
  }

  var body: some View {
    VStack(spacing: 6) {
      TextField("Search emoji", text: $search)
        .textFieldStyle(.roundedBorder)
        .padding(.horizontal, 10).padding(.top, 10)
      ScrollViewReader { proxy in
        if search.isEmpty {
          HStack(spacing: 0) {
            ForEach(Array(Self.groups.enumerated()), id: \.offset) { index, group in
              Button {
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(index, anchor: .top) }
              } label: {
                Text(verbatim: group.icon).font(.system(size: 15)).frame(maxWidth: .infinity, minHeight: 24)
                  .contentShape(Rectangle())
              }
              .buttonStyle(EmojiCell())
              .help(Text(group.title))
              .accessibilityLabel(Text(group.title))
            }
          }
          .padding(.horizontal, 8)
        }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            if !search.isEmpty {
              if found.isEmpty {
                Text("No emoji match").font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 6)
              } else {
                section("Results", found)
              }
            } else {
              if !recent.isEmpty { section("Recent", recent) }
              ForEach(Array(Self.groups.enumerated()), id: \.offset) { index, group in
                section(group.title, group.emoji).id(index)
              }
            }
          }
          .padding(.horizontal, 10).padding(.bottom, 10)
        }
      }
    }
    .frame(width: 300, height: 360)
  }

  private func section(_ title: LocalizedStringResource, _ emoji: [String]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).textCase(.uppercase)
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: 9), spacing: 2) {
        ForEach(emoji, id: \.self) { item in
          Button {
            pick(item)
            recent = Self.recent()
          } label: {
            Text(verbatim: item).font(.system(size: 20)).frame(width: 30, height: 30).contentShape(Rectangle())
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

// Reactions on a message in a chat, a group or Global: one emoji each. The quick six are in
// its right-click menu, any other emoji is under More…, and a double-click reacts ❤️.
enum Reactions {
  static let quick = ["❤️", "👍", "😂", "😮", "😢", "🔥"]
  static let doubleClick = "❤️"

  // Each emoji once, in the order it was first chosen, with who chose it.
  static func grouped(_ reactions: [Reaction]) -> [(emoji: String, by: [String])] {
    var order: [String] = []
    var by: [String: [String]] = [:]
    for reaction in reactions {
      if by[reaction.emoji] == nil { order.append(reaction.emoji) }
      by[reaction.emoji, default: []].append(reaction.by)
    }
    return order.map { ($0, by[$0] ?? []) }
  }
}

// Under a message: a chip for each emoji with how many chose it, tinted when one is yours.
// Clicking one gives or takes back yours (when `toggle` is set); the pointer shows who.
struct ReactionChips: View {
  var reactions: [Reaction]
  var me: String?
  var name: (String) -> String
  var toggle: ((String) -> Void)?
  @Environment(\.theme) private var theme

  var body: some View {
    FlowLayout(spacing: 4) {
      ForEach(Reactions.grouped(reactions), id: \.emoji) { group in
        chip(group.emoji, by: group.by)
      }
    }
  }

  private func chip(_ emoji: String, by: [String]) -> some View {
    let mine = me.map(by.contains) ?? false
    let names = ListFormatter.localizedString(byJoining: by.map(name))
    return Button {
      toggle?(emoji)
    } label: {
      HStack(spacing: 3) {
        Text(verbatim: emoji).font(theme.font(12))
        if by.count > 1 {
          Text(by.count, format: .number).font(theme.font(10.5, bold: mine))
            .foregroundStyle(mine ? theme.accent : theme.secondary)
        }
      }
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(Capsule().fill(mine ? theme.accent.opacity(0.15) : theme.surface))
      .overlay(Capsule().strokeBorder(mine ? theme.accent : theme.border, lineWidth: 1))
      .contentShape(Capsule())
    }
    .buttonStyle(.hoverLift)
    .disabled(toggle == nil)
    .help(names)
    .accessibilityLabel(Text(verbatim: "\(emoji) \(names)"))
    .accessibilityHint(mine ? Text("Takes back your reaction") : Text("Reacts with this"))
  }
}

// "React" in a message's right-click menu: the quick six (and yours, if it's another) with a
// tick on yours, which takes it back, and More… for every emoji.
struct ReactMenu: View {
  var mine: String?
  var pick: (String) -> Void
  var more: () -> Void

  var body: some View {
    Menu("React") {
      ForEach(Reactions.quick + (mine.map { Reactions.quick.contains($0) ? [] : [$0] } ?? []), id: \.self) { emoji in
        Toggle(isOn: Binding(get: { mine == emoji }, set: { _ in pick(emoji) })) { Text(verbatim: emoji) }
      }
      Divider()
      Button("More…", action: more)
    }
  }
}

// Left to right, onto the next line when the row is full.
struct FlowLayout: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let frames = place(subviews, width: proposal.width ?? .infinity)
    return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (subview, frame) in zip(subviews, place(subviews, width: bounds.width)) {
      subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
    }
  }

  private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var line: CGFloat = 0
    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width {
        x = 0
        y += line + spacing
        line = 0
      }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      x += size.width + spacing
      line = max(line, size.height)
    }
    return frames
  }
}
