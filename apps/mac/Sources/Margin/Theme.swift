import AppKit
import SwiftUI

// Every colour, font, shape and material the drawer uses comes from a Theme. The built-in
// themes below are just values of it, each with a light and a dark version (Midnight is
// always dark), and Custom is one of them with your changes on top (CustomTheme.swift).
struct Theme {
  var background: Color
  var surface: Color
  var hover: Color
  var text: Color
  var secondary: Color
  var tertiary: Color
  var divider: Color
  var border: Color
  var accent: Color
  var onAccent: Color = .white
  var inTool: Color
  var idle: Color
  var offline: Color
  var unread: Color
  var onUnread: Color
  var danger: Color

  // Frosted glass behind the panel and strip; `background` then tints it.
  var glass: NSVisualEffectView.Material?

  // Body text, and headings and names.
  var design: Font.Design = .default
  var headingDesign: Font.Design = .default
  var weight: Font.Weight = .regular
  var strong: Font.Weight = .semibold

  var radius: CGFloat = 12
  var rowRadius: CGFloat = 7
  var controlRadius: CGFloat = 8
  var bubbleRadius: CGFloat = 13
  var stripRadius: CGFloat = 5
  var borderWidth: CGFloat = 1

  var panelWidth: CGFloat = 260
  var stripWidth: CGFloat = 8
  var dot: CGFloat = 5
  // The strip: space between dots, padding at each end, and the height of its +N and unread labels.
  var stripSpacing: CGFloat = 7
  var stripPadding: CGFloat = 8
  var stripLabel: CGFloat = 9
  // Dots in rows, the menu bar and the profile, and the shape of every presence dot.
  var rowDot: CGFloat = 7
  var dotShape: DotShape = .circle

  // An installed typeface instead of the system one, and a scale for every text size.
  var fontName: String?
  var textScale: CGFloat = 1
  // Fine horizontal stripes behind the panel, and a bevelled edge.
  var pinstripes = false
  var bevel = false
  // Apple's Liquid Glass for the panel (instead of `glass`), with a rim that catches the light.
  var liquid = false
  // A paper grain, a CRT's scanlines, and an Aqua gel shine across the top.
  var grain = false
  var scanlines = false
  var gloss = false

  func font(_ size: CGFloat, bold: Bool = false, heading: Bool = false) -> Font {
    let size = size * textScale
    if let fontName { return .custom(fontName, size: size).weight(bold ? strong : weight) }
    return .system(size: size, weight: bold ? strong : weight, design: heading ? headingDesign : design)
  }
  // A corner nested inside the panel follows its curve: the panel's radius minus how far in
  // it sits, never sharper than a small minimum.
  func nested(_ inset: CGFloat) -> CGFloat { max(radius - inset, 4) }

  // Where an agent's turn is, in colour: working in the in-a-tool colour, asking for approval
  // in the idle one, waiting in the accent; open (or nothing) in plain text.
  func turnColor(_ state: String?) -> Color {
    switch state {
    case "working": inTool
    case "approval": idle
    case "waiting": accent
    default: text
    }
  }

  var body: Font { font(13) }
  var bodyBold: Font { font(13, bold: true, heading: true) }
  var small: Font { font(11.5) }
  var caption: Font { font(11) }
  var mono: Font { .system(size: 11 * textScale, weight: weight, design: .monospaced) }
  var section: Font { font(10, bold: true) }
  var title: Font { font(16, bold: true, heading: true) }
}

enum ThemeStyle: String, CaseIterable, Identifiable {
  case graphite, glass, paper, terminal, contrast, classic, gel, modernGlass, midnight, custom
  var id: String { rawValue }

  var name: LocalizedStringResource {
    switch self {
    case .graphite: "Graphite"
    case .glass: "Glass"
    case .paper: "Paper"
    case .terminal: "Terminal"
    case .contrast: "High Contrast"
    case .classic: "Classic"
    case .gel: "Gel"
    case .modernGlass: "Modern Glass"
    case .midnight: "Midnight"
    case .custom: "Custom"
    }
  }

  // Shown dark whatever the Appearance setting says.
  var alwaysDark: Bool { self == .midnight }

  func theme(dark: Bool, accent: Color) -> Theme {
    let rgb = { (r: Double, g: Double, b: Double) in Color(red: r / 255, green: g / 255, blue: b / 255) }
    switch (self, dark) {
    // Plain macOS and solid: the greys System Settings uses, nothing showing through.
    case (.graphite, true):
      return Theme(
        background: rgb(30, 30, 32), surface: .white.opacity(0.08), hover: .white.opacity(0.07),
        text: rgb(245, 245, 247), secondary: rgb(161, 161, 166), tertiary: rgb(142, 142, 147),
        divider: .white.opacity(0.08), border: .white.opacity(0.12), accent: accent,
        inTool: rgb(48, 209, 88), idle: rgb(255, 214, 10), offline: rgb(142, 142, 147),
        unread: rgb(255, 214, 10), onUnread: rgb(28, 28, 30), danger: rgb(255, 105, 97))
    case (.graphite, false):
      return Theme(
        background: rgb(246, 246, 248), surface: .black.opacity(0.05), hover: .black.opacity(0.05),
        text: rgb(29, 29, 31), secondary: rgb(99, 99, 104), tertiary: rgb(110, 110, 115),
        divider: .black.opacity(0.08), border: .black.opacity(0.12), accent: accent,
        inTool: rgb(36, 138, 61), idle: rgb(178, 120, 0), offline: rgb(110, 110, 115),
        unread: rgb(178, 120, 0), onUnread: .white, danger: rgb(215, 0, 21))

    // Frosted: heavy blur behind a milky tint and a fine white edge, readable over anything.
    case (.glass, true):
      return Theme(
        background: rgb(36, 36, 42).opacity(0.5), surface: .white.opacity(0.12), hover: .white.opacity(0.10),
        text: .white, secondary: .white.opacity(0.78), tertiary: .white.opacity(0.66),
        divider: .white.opacity(0.14), border: .white.opacity(0.26), accent: accent,
        inTool: rgb(48, 209, 88), idle: rgb(255, 214, 10), offline: .white.opacity(0.62),
        unread: rgb(255, 214, 10), onUnread: rgb(28, 28, 30), danger: rgb(255, 120, 112),
        glass: .hudWindow, radius: 16, rowRadius: 9, controlRadius: 10, stripRadius: 6)
    case (.glass, false):
      return Theme(
        background: rgb(250, 250, 252).opacity(0.55), surface: .white.opacity(0.55), hover: .white.opacity(0.45),
        text: .black.opacity(0.9), secondary: .black.opacity(0.66), tertiary: .black.opacity(0.58),
        divider: .black.opacity(0.08), border: .white.opacity(0.8), accent: accent,
        inTool: rgb(36, 138, 61), idle: rgb(168, 111, 0), offline: .black.opacity(0.55),
        unread: rgb(168, 111, 0), onUnread: .white, danger: rgb(200, 0, 20),
        glass: .popover, radius: 16, rowRadius: 9, controlRadius: 10, stripRadius: 6)

    // A printed page: warm cream with a grain, serif type throughout, ink-dark text. Dark is the
    // same page by lamplight.
    case (.paper, true):
      return Theme(
        background: rgb(42, 36, 29), surface: rgb(255, 240, 210).opacity(0.07), hover: rgb(255, 240, 210).opacity(0.06),
        text: rgb(239, 230, 212), secondary: rgb(194, 180, 156), tertiary: rgb(169, 155, 132),
        divider: rgb(255, 240, 210).opacity(0.12), border: rgb(255, 240, 210).opacity(0.2), accent: accent,
        inTool: rgb(124, 197, 142), idle: rgb(224, 178, 82), offline: rgb(169, 155, 132),
        unread: rgb(224, 178, 82), onUnread: rgb(42, 36, 29), danger: rgb(240, 128, 112),
        design: .serif, headingDesign: .serif, radius: 6, rowRadius: 3, controlRadius: 4, bubbleRadius: 8,
        stripRadius: 2, grain: true)
    case (.paper, false):
      return Theme(
        background: rgb(244, 238, 224), surface: rgb(90, 70, 40).opacity(0.06), hover: rgb(90, 70, 40).opacity(0.06),
        text: rgb(42, 36, 29), secondary: rgb(94, 84, 72), tertiary: rgb(111, 100, 85),
        divider: rgb(60, 45, 30).opacity(0.14), border: rgb(60, 45, 30).opacity(0.3), accent: accent,
        inTool: rgb(47, 122, 67), idle: rgb(143, 94, 18), offline: rgb(111, 100, 85),
        unread: rgb(143, 94, 18), onUnread: .white, danger: rgb(170, 40, 30),
        design: .serif, headingDesign: .serif, radius: 6, rowRadius: 3, controlRadius: 4, bubbleRadius: 8,
        stripRadius: 2, grain: true)

    // A phosphor screen: green on black with scanlines, square everything. Light is Terminal's
    // Man Page: black type on pale yellow.
    case (.terminal, true):
      return Theme(
        background: rgb(4, 8, 4).opacity(0.98), surface: rgb(90, 255, 120).opacity(0.07), hover: rgb(90, 255, 120).opacity(0.08),
        text: rgb(185, 246, 178), secondary: rgb(121, 216, 115), tertiary: rgb(95, 184, 90),
        divider: rgb(90, 255, 120).opacity(0.16), border: rgb(90, 255, 120).opacity(0.35), accent: accent,
        inTool: rgb(93, 255, 122), idle: rgb(255, 204, 51), offline: rgb(95, 184, 90),
        unread: rgb(255, 204, 51), onUnread: .black, danger: rgb(255, 110, 100),
        design: .monospaced, headingDesign: .monospaced,
        radius: 2, rowRadius: 0, controlRadius: 2, bubbleRadius: 2, stripRadius: 1, dotShape: .square, scanlines: true)
    case (.terminal, false):
      return Theme(
        background: rgb(253, 243, 190), surface: .black.opacity(0.05), hover: .black.opacity(0.06),
        text: rgb(26, 26, 26), secondary: rgb(74, 70, 54), tertiary: rgb(90, 85, 68),
        divider: .black.opacity(0.14), border: .black.opacity(0.35), accent: accent,
        inTool: rgb(26, 127, 55), idle: rgb(138, 90, 0), offline: rgb(90, 85, 68),
        unread: rgb(138, 90, 0), onUnread: .white, danger: rgb(190, 20, 30),
        design: .monospaced, headingDesign: .monospaced,
        radius: 2, rowRadius: 0, controlRadius: 2, bubbleRadius: 2, stripRadius: 1, dotShape: .square)

    // Nothing but legibility: pure black and white, heavy outlines, bold type.
    case (.contrast, true):
      return Theme(
        background: .black, surface: .white.opacity(0.14), hover: .white.opacity(0.18),
        text: .white, secondary: rgb(235, 235, 235), tertiary: rgb(215, 215, 215),
        divider: .white.opacity(0.55), border: .white, accent: accent,
        inTool: rgb(52, 224, 90), idle: rgb(255, 214, 10), offline: rgb(215, 215, 215),
        unread: rgb(255, 214, 10), onUnread: .black, danger: rgb(255, 120, 120),
        weight: .medium, strong: .heavy, radius: 8, borderWidth: 2, dotShape: .ring)
    case (.contrast, false):
      return Theme(
        background: .white, surface: .black.opacity(0.08), hover: .black.opacity(0.12),
        text: .black, secondary: rgb(30, 30, 30), tertiary: rgb(55, 55, 55),
        divider: .black.opacity(0.55), border: .black, accent: accent,
        inTool: rgb(0, 110, 36), idle: rgb(125, 80, 0), offline: rgb(55, 55, 55),
        unread: rgb(125, 80, 0), onUnread: .white, danger: rgb(176, 0, 32),
        weight: .medium, strong: .heavy, radius: 8, borderWidth: 2, dotShape: .ring)

    // Mac OS 8 platinum: grey, black outlines, raised bevels, square corners, bold type.
    case (.classic, false):
      return Theme(
        background: rgb(221, 221, 221), surface: rgb(238, 238, 238), hover: rgb(204, 204, 255).opacity(0.6),
        text: .black, secondary: rgb(51, 51, 51), tertiary: rgb(68, 68, 68),
        divider: .black.opacity(0.35), border: .black, accent: accent,
        inTool: rgb(0, 153, 0), idle: rgb(168, 110, 0), offline: rgb(68, 68, 68),
        unread: rgb(204, 0, 0), onUnread: .white, danger: rgb(204, 0, 0),
        strong: .heavy, radius: 2, rowRadius: 0, controlRadius: 2, bubbleRadius: 3, stripRadius: 0,
        dotShape: .square, bevel: true)
    case (.classic, true):
      return Theme(
        background: rgb(74, 74, 74), surface: rgb(61, 61, 61), hover: .white.opacity(0.12),
        text: rgb(240, 240, 240), secondary: rgb(208, 208, 208), tertiary: rgb(189, 189, 189),
        divider: .black.opacity(0.5), border: .black, accent: accent,
        inTool: rgb(80, 220, 80), idle: rgb(240, 180, 40), offline: rgb(189, 189, 189),
        unread: rgb(240, 60, 60), onUnread: .white, danger: rgb(255, 110, 110),
        strong: .heavy, radius: 2, rowRadius: 0, controlRadius: 2, bubbleRadius: 3, stripRadius: 0,
        dotShape: .square, bevel: true)

    // Aqua, 2001: pinstripes, a gel shine, candy colours, soft and round. Dark is Aqua graphite.
    case (.gel, false):
      return Theme(
        background: rgb(236, 236, 236), surface: rgb(251, 251, 251), hover: rgb(56, 117, 215).opacity(0.14),
        text: .black, secondary: rgb(79, 79, 79), tertiary: rgb(94, 94, 94),
        divider: .black.opacity(0.12), border: .black.opacity(0.3), accent: accent,
        inTool: rgb(40, 170, 60), idle: rgb(200, 138, 0), offline: rgb(94, 94, 94),
        unread: rgb(220, 40, 40), onUnread: .white, danger: rgb(200, 30, 30),
        radius: 14, rowRadius: 9, controlRadius: 11, bubbleRadius: 16, stripRadius: 6,
        pinstripes: true, gloss: true)
    case (.gel, true):
      return Theme(
        background: rgb(46, 47, 52), surface: rgb(58, 59, 65), hover: rgb(138, 155, 176).opacity(0.2),
        text: rgb(240, 240, 242), secondary: rgb(185, 185, 191), tertiary: rgb(163, 163, 169),
        divider: .white.opacity(0.10), border: .white.opacity(0.2), accent: accent,
        inTool: rgb(70, 210, 90), idle: rgb(245, 190, 40), offline: rgb(163, 163, 169),
        unread: rgb(255, 80, 70), onUnread: .white, danger: rgb(255, 110, 100),
        radius: 14, rowRadius: 9, controlRadius: 11, bubbleRadius: 16, stripRadius: 6,
        pinstripes: true, gloss: true)

    // Today's glass (macOS 26's Liquid Glass material): almost clear, barely blurred, a bright
    // rim that catches the light, very round.
    case (.modernGlass, true):
      return Theme(
        background: .black.opacity(0.42), surface: .white.opacity(0.12), hover: .white.opacity(0.12),
        text: .white, secondary: .white.opacity(0.84), tertiary: .white.opacity(0.72),
        divider: .white.opacity(0.18), border: .white.opacity(0.22), accent: accent,
        inTool: rgb(61, 220, 110), idle: rgb(255, 214, 10), offline: .white.opacity(0.65),
        unread: rgb(255, 214, 10), onUnread: rgb(28, 28, 30), danger: rgb(255, 120, 112),
        radius: 26, rowRadius: 14, controlRadius: 16, bubbleRadius: 20, stripRadius: 10, liquid: true)
    case (.modernGlass, false):
      return Theme(
        background: .white.opacity(0.5), surface: .white.opacity(0.4), hover: .white.opacity(0.3),
        text: .black.opacity(0.9), secondary: .black.opacity(0.7), tertiary: .black.opacity(0.6),
        divider: .black.opacity(0.08), border: .white.opacity(0.6), accent: accent,
        inTool: rgb(31, 138, 58), idle: rgb(154, 101, 0), offline: .black.opacity(0.55),
        unread: rgb(154, 101, 0), onUnread: .white, danger: rgb(200, 0, 20),
        radius: 26, rowRadius: 14, controlRadius: 16, bubbleRadius: 20, stripRadius: 10, liquid: true)

    // A night sky, always dark: navy rather than grey, cool blue-grey text, a moonlit mint.
    case (.midnight, _):
      return Theme(
        background: rgb(10, 16, 32), surface: rgb(120, 150, 255).opacity(0.09), hover: rgb(120, 150, 255).opacity(0.1),
        text: rgb(230, 236, 255), secondary: rgb(154, 167, 199), tertiary: rgb(131, 145, 179),
        divider: rgb(120, 150, 255).opacity(0.12), border: rgb(120, 150, 255).opacity(0.22), accent: accent,
        inTool: rgb(94, 230, 181), idle: rgb(245, 215, 110), offline: rgb(131, 145, 179),
        unread: rgb(245, 215, 110), onUnread: rgb(10, 16, 32), danger: rgb(255, 120, 130),
        radius: 12, rowRadius: 7, controlRadius: 8, bubbleRadius: 13, stripRadius: 5)

    // Resolved with your changes by Prefs.theme(dark:); on its own it's Graphite.
    case (.custom, _):
      return ThemeStyle.graphite.theme(dark: dark, accent: accent)
    }
  }
}

// In System Settings' order.
enum Accent: String, CaseIterable, Identifiable {
  case blue, purple, pink, red, orange, yellow, green, graphite
  var id: String { rawValue }
  var name: LocalizedStringResource {
    switch self {
    case .blue: "Blue"
    case .purple: "Purple"
    case .pink: "Pink"
    case .red: "Red"
    case .orange: "Orange"
    case .yellow: "Yellow"
    case .green: "Green"
    case .graphite: "Graphite"
    }
  }
  var color: Color {
    switch self {
    case .blue: Color(red: 10 / 255, green: 132 / 255, blue: 1)
    case .purple: Color(red: 175 / 255, green: 82 / 255, blue: 222 / 255)
    case .pink: Color(red: 1, green: 55 / 255, blue: 95 / 255)
    case .red: Color(red: 1, green: 59 / 255, blue: 48 / 255)
    case .orange: Color(red: 1, green: 149 / 255, blue: 0)
    case .yellow: Color(red: 1, green: 204 / 255, blue: 0)
    case .green: Color(red: 40 / 255, green: 160 / 255, blue: 70 / 255)
    case .graphite: Color(red: 128 / 255, green: 128 / 255, blue: 133 / 255)
    }
  }
}

private struct ThemeKey: EnvironmentKey {
  static let defaultValue = ThemeStyle.graphite.theme(dark: true, accent: Accent.blue.color)
}

extension EnvironmentValues {
  var theme: Theme {
    get { self[ThemeKey.self] }
    set { self[ThemeKey.self] = newValue }
  }
}

// Frosted glass that blurs whatever is behind the window.
struct VisualEffect: NSViewRepresentable {
  var material: NSVisualEffectView.Material

  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.blendingMode = .behindWindow
    view.state = .active
    view.material = material
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {
    view.material = material
  }
}

extension View {
  // The theme's panel surface in a shape: Liquid Glass, frosted glass with a tint, or a solid
  // fill, with its texture (pinstripes, grain, scanlines), then the border and any bevel, rim
  // or shine.
  func themeSurface<S: InsettableShape>(_ shape: S, _ theme: Theme) -> some View {
    background {
      ZStack {
        if theme.liquid {
          // Regular, not clear: clear glass leaves what's behind sharp enough to read through the text.
          Color.clear.glassEffect(.regular, in: shape)
        } else if let glass = theme.glass {
          VisualEffect(material: glass)
        }
        theme.background
        if theme.pinstripes { Pinstripes(color: theme.text.opacity(0.06)) }
        if theme.scanlines { Pinstripes(color: theme.inTool.opacity(0.05), gap: 2) }
        if theme.grain { Grain(color: theme.text.opacity(0.07)) }
      }
      .clipShape(shape)
    }
    .overlay(shape.strokeBorder(theme.border, lineWidth: theme.borderWidth))
    // Decoration only: clicks go through to the drawer underneath.
    .overlay {
      ZStack {
        if theme.bevel {
          shape.inset(by: theme.borderWidth)
            .strokeBorder(
              LinearGradient(
                colors: [.white.opacity(0.75), .black.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing),
              lineWidth: 1)
        }
        if theme.liquid {
          // Light catching the top edge and, more faintly, the bottom.
          shape.strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.9), .white.opacity(0.08), .white.opacity(0.08), .white.opacity(0.4)],
              startPoint: .top, endPoint: .bottom),
            lineWidth: 1.2)
        }
        if theme.gloss {
          // Aqua's gel: a soft white shine over the top of the panel.
          LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.12))
            .clipShape(shape)
        }
      }
      .allowsHitTesting(false)
    }
  }
}

extension View {
  // Scrolling content fades out softly at the top and bottom instead of being cut off. Keep
  // `height` within the content's own padding, so nothing is faded when scrolled to an end.
  func edgeFade(_ height: CGFloat = 8) -> some View {
    // macOS 26 adds its own blurred bar at a scroll view's edges, which shows as a band over
    // the glass themes; this soft fade replaces it.
    scrollEdgeEffectHidden(true, for: .all)
    .mask {
      VStack(spacing: 0) {
        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: height)
        Rectangle()
        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: height)
      }
    }
  }
}

// Horizontal pinstripes, one point on and `gap` off; with a wider gap, a screen's scanlines.
struct Pinstripes: View {
  var color: Color
  var gap: CGFloat = 1
  var body: some View {
    Canvas { context, size in
      var y: CGFloat = 0
      while y < size.height {
        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(color))
        y += 1 + gap
      }
    }
    .allowsHitTesting(false)
  }
}

// A paper grain: fine specks scattered the same way every time.
struct Grain: View {
  var color: Color
  var body: some View {
    Canvas { context, size in
      var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
      func next() -> CGFloat {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(seed >> 33) / CGFloat(1 << 31)
      }
      let count = Int(size.width * size.height / 30)
      var specks = Path()
      for _ in 0..<count {
        specks.addRect(CGRect(x: next() * size.width, y: next() * size.height, width: 0.8, height: 0.8))
      }
      context.fill(specks, with: .color(color))
    }
    .allowsHitTesting(false)
  }
}

enum DotShape: String, Codable, CaseIterable, Identifiable {
  case circle, square, diamond, ring
  var id: String { rawValue }
  var name: LocalizedStringResource {
    switch self {
    case .circle: "Circle"
    case .square: "Square"
    case .diamond: "Diamond"
    case .ring: "Ring"
    }
  }
}

// The outline of a presence dot.
struct DotPath: InsettableShape {
  var shape: DotShape
  var amount: CGFloat = 0

  func path(in rect: CGRect) -> Path {
    let r = rect.insetBy(dx: amount, dy: amount)
    switch shape {
    case .circle, .ring:
      return Path(ellipseIn: r)
    case .square:
      return Path(roundedRect: r, cornerRadius: r.width * 0.22)
    case .diamond:
      return Path { p in
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
      }
    }
  }

  func inset(by amount: CGFloat) -> DotPath { DotPath(shape: shape, amount: self.amount + amount) }
}

// A friend's presence in the theme's dot shape and colours: filled in a tool, half-filled when
// idle, hollow when offline. Idle differs in shape, so it never depends on colour alone.
// A friend's dot on the strip or in the menu bar, ringed in the unread colour while they have
// a message waiting (Settings → Placement → Unread).
struct FriendDot: View {
  var status: String
  var size: CGFloat
  var ringed: Bool
  @Environment(\.theme) private var theme

  var body: some View {
    PresenceDot(status: status, size: size)
      .padding(ringed ? 1.5 : 0)
      .overlay { if ringed { Circle().strokeBorder(theme.unread, lineWidth: 1.2) } }
      .padding(ringed ? 0 : 1.5)
  }
}

struct PresenceDot: View {
  enum State { case tool, idle, offline }
  var state: State
  var size: CGFloat
  @Environment(\.theme) private var theme

  init(_ state: State, size: CGFloat) {
    self.state = state
    self.size = size
  }

  init(status: String, size: CGFloat) {
    self.init(status == "idle" ? .idle : status == "offline" ? .offline : .tool, size: size)
  }

  var body: some View {
    let shape = DotPath(shape: theme.dotShape)
    Group {
      switch state {
      case .tool:
        if theme.dotShape == .ring {
          shape.strokeBorder(theme.inTool, lineWidth: max(1.5, size * 0.28))
        } else {
          shape.fill(theme.inTool)
        }
      case .idle:
        shape.strokeBorder(theme.idle, lineWidth: 1)
          .overlay(shape.fill(theme.idle).mask(HStack(spacing: 0) { Rectangle(); Color.clear }))
      case .offline:
        shape.strokeBorder(theme.offline, lineWidth: 1)
      }
    }
    .frame(width: size, height: size)
  }
}
