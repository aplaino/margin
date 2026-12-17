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

// Hover for every button, in the theme's own colours. A button with no fill of its own (an
// icon, plain text, a row) gets a soft rounded fill in the hover colour; one that has its own
// (an accent button, a card, a swatch) lifts instead: lighter in a dark theme, darker in a
// light one. Pressing deepens either. Rows that draw their own hover keep `.plain`.
struct HoverStyle: ButtonStyle {
  enum Kind { case fill, lift }
  var kind: Kind
  // How far the fill reaches past a label with no padding of its own (plain text).
  var bleed: CGFloat = 0

  func makeBody(configuration: Configuration) -> some View {
    HoverBody(label: configuration.label, pressed: configuration.isPressed, kind: kind, bleed: bleed)
  }

  private struct HoverBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let kind: Kind
    let bleed: CGFloat
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
      Group {
        switch kind {
        case .fill: label.hoverFill(hovering && enabled, pressed: pressed, bleed: bleed)
        case .lift: label.hoverLift(hovering && enabled, pressed: pressed)
        }
      }
      .onHover { hovering = $0 }
    }
  }
}

// Text actions: the theme's accent, underlined under the pointer, dimmed while pressed.
struct HoverLinkStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    LinkBody(label: configuration.label, pressed: configuration.isPressed)
  }

  private struct LinkBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
      label
        .foregroundStyle(enabled ? theme.accent : theme.tertiary)
        .underline(hovering && enabled)
        .opacity(pressed ? 0.6 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
  }
}

extension ButtonStyle where Self == HoverStyle {
  static var hoverFill: HoverStyle { HoverStyle(kind: .fill) }
  static func hoverFill(bleed: CGFloat) -> HoverStyle { HoverStyle(kind: .fill, bleed: bleed) }
  static var hoverLift: HoverStyle { HoverStyle(kind: .lift) }
}

extension ButtonStyle where Self == HoverLinkStyle {
  static var hoverLink: HoverLinkStyle { HoverLinkStyle() }
}

// The same two looks for controls that aren't Buttons (the nudge wave's press and hold).
private struct HoverFill: ViewModifier {
  var on: Bool
  var pressed: Bool
  var bleed: CGFloat
  @Environment(\.theme) private var theme

  func body(content: Content) -> some View {
    content.background {
      let shape = RoundedRectangle(cornerRadius: theme.nested(8))
      ZStack {
        if on || pressed { shape.fill(theme.hover) }
        if pressed { shape.fill(theme.hover) }
      }
      .padding(.horizontal, -bleed).padding(.vertical, -bleed / 3)
      .animation(.easeOut(duration: 0.12), value: on)
    }
  }
}

private struct HoverLift: ViewModifier {
  var on: Bool
  var pressed: Bool
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    let step = scheme == .dark ? 0.07 : -0.05
    content
      .brightness(pressed ? step * 2 : on ? step : 0)
      .animation(.easeOut(duration: 0.12), value: on)
  }
}

extension View {
  func hoverFill(_ on: Bool, pressed: Bool = false, bleed: CGFloat = 0) -> some View {
    modifier(HoverFill(on: on, pressed: pressed, bleed: bleed))
  }

  func hoverLift(_ on: Bool, pressed: Bool = false) -> some View {
    modifier(HoverLift(on: on, pressed: pressed))
  }
}
