import AppKit
import SwiftUI

// After the welcome window, a bubble that points at where Margin now lives: under its menu bar
// item, or beside the strip. It stays until the drawer opens (clicking the bubble opens it too),
// so the first thing people learn is where to find Margin again.
@MainActor
final class Callout {
  private let panel: DrawerPanel
  private let view: NSHostingView<AnyView>

  // `anchor` is the item or strip in screen coordinates; `below` points up at a menu bar item,
  // otherwise it points right at a strip on the right edge (or left at one on the left edge).
  init(model: AppModel, anchor: NSRect, below: Bool, leftEdge: Bool, onOpen: @escaping () -> Void) {
    let direction: CalloutBubble.Arrow = below ? .up : (leftEdge ? .left : .right)
    view = NSHostingView(
      rootView: AnyView(Themed(model: model) { CalloutBubble(arrow: direction, menuBar: below, onOpen: onOpen) }))
    panel = DrawerPanel(content: view)
    panel.level = .statusBar
    let size = view.fittingSize
    let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
    let visible = screen?.frame ?? anchor
    var origin: NSPoint
    switch direction {
    case .up: origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 4)
    case .right: origin = NSPoint(x: anchor.minX - size.width - 6, y: anchor.midY - size.height / 2)
    case .left: origin = NSPoint(x: anchor.maxX + 6, y: anchor.midY - size.height / 2)
    }
    origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
    panel.setFrame(NSRect(origin: origin, size: size), display: true)
  }

  func show() {
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
  }

  func close() {
    panel.orderOut(nil)
  }
}

struct CalloutBubble: View {
  enum Arrow { case up, left, right }
  var arrow: Arrow
  var menuBar: Bool
  var onOpen: () -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.theme) private var theme

  var body: some View {
    let bubble = Button(action: onOpen) {
      VStack(alignment: .leading, spacing: 4) {
        Text(menuBar ? "Margin lives up here" : "Margin lives on this edge")
          .font(theme.font(13, bold: true))
        Text(hint).font(theme.small).foregroundStyle(theme.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(width: 210, alignment: .leading)
      .padding(12)
      .background(RoundedRectangle(cornerRadius: 12).fill(theme.background))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.accent, lineWidth: 1.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.hoverLift)
    .accessibilityHint(Text("Opens Margin"))

    Group {
      switch arrow {
      case .up: VStack(spacing: -1) { pointer.rotationEffect(.degrees(0)); bubble }
      case .right: HStack(spacing: -1) { bubble; pointer.rotationEffect(.degrees(90)) }
      case .left: HStack(spacing: -1) { pointer.rotationEffect(.degrees(-90)); bubble }
      }
    }
    .padding(4)
    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
    .foregroundStyle(theme.text)
  }

  // "Click it, or press ⌥M from anywhere. Setup carries on inside."
  private var hint: String {
    let open =
      menuBar
      ? String(localized: "Click the dots to open it.")
      : String(localized: "Hover over or click the strip to open it.")
    let hotkey = model.prefs.openOnHotkey ? " " + String(localized: "Or press ⌥M from anywhere.") : ""
    return open + hotkey + " " + String(localized: "Setup carries on inside.")
  }

  private var pointer: some View {
    Triangle().fill(theme.accent).frame(width: 16, height: 9)
  }
}

private struct Triangle: Shape {
  func path(in rect: CGRect) -> Path {
    Path { p in
      p.move(to: CGPoint(x: rect.midX, y: rect.minY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      p.closeSubpath()
    }
  }
}
