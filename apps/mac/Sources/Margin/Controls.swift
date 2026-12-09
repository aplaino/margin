import SwiftUI

// Something on the Add or Settings tab you can reach with ↑/↓: Space or Return presses it,
// ←/→ step through its choices. Its closures run later, so they must read state when called.
struct Control: Equatable {
  let id: String
  var press: () -> Void
  var adjust: ((Int) -> Void)?

  static func == (a: Control, b: Control) -> Bool { a.id == b.id }
}

// The controls on screen, top to bottom.
struct Controls: PreferenceKey {
  static let defaultValue: [Control] = []
  static func reduce(value: inout [Control], nextValue: () -> [Control]) { value += nextValue() }
}

extension View {
  func control(_ id: String, press: @escaping () -> Void, adjust: ((Int) -> Void)? = nil) -> some View {
    modifier(Outlined(control: Control(id: id, press: press, adjust: adjust)))
  }

  func control(_ id: String, toggle: Binding<Bool>) -> some View {
    control(id, press: { toggle.wrappedValue.toggle() })
  }

  // Return or Space moves on to the next choice; ←/→ go back and forth without wrapping.
  func control<Value: Equatable>(_ id: String, choice: Binding<Value>, from choices: [Value]) -> some View {
    let step = { (delta: Int, wrap: Bool) in
      let index = choices.firstIndex(of: choice.wrappedValue) ?? 0
      let next = wrap ? (index + delta) % choices.count : min(max(index + delta, 0), choices.count - 1)
      choice.wrappedValue = choices[next]
    }
    return control(id, press: { step(1, true) }, adjust: { step($0, false) })
  }
}

// The accent outline on the control picked with the keyboard.
private struct Outlined: ViewModifier {
  var control: Control
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme
  @Environment(\.isEnabled) private var enabled

  func body(content: Content) -> some View {
    content
      .overlay {
        RoundedRectangle(cornerRadius: theme.controlRadius + 3)
          .strokeBorder(model.keyboardNav && model.cursor == control.id ? theme.accent : .clear, lineWidth: 1.5)
          .padding(-3)
          .allowsHitTesting(false)
      }
      .id(control.id)
      .preference(key: Controls.self, value: enabled ? [control] : [])
  }
}

// A checkbox ↑/↓ can reach, named by its title unless that isn't unique.
struct Check: View {
  var title: LocalizedStringResource
  var isOn: Binding<Bool>
  var id: String?

  init(_ title: LocalizedStringResource, isOn: Binding<Bool>, id: String? = nil) {
    self.title = title
    self.isOn = isOn
    self.id = id
  }

  var body: some View {
    Toggle(isOn: isOn) { Text(title) }.control(id ?? String(localized: title), toggle: isOn)
  }
}

// The chevron at the top left of a page. The whole square takes the click, not just the
// glyph's pixels (all a plain button counts), and it lights up under the pointer.
struct BackButton: View {
  @Environment(\.theme) private var theme
  @State private var hovering = false
  var label: LocalizedStringResource
  var action: () -> Void

  init(_ label: LocalizedStringResource, action: @escaping () -> Void) {
    self.label = label
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: "chevron.left").font(theme.font(13, bold: true)).foregroundStyle(theme.secondary)
        .frame(width: 30, height: 30)
        .background(RoundedRectangle(cornerRadius: theme.nested(8)).fill(hovering ? theme.hover : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel(Text(label))
  }
}
