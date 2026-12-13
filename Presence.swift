import AppKit
import SwiftUI

struct PresenceMark: View {
  var hasOffer = false
  var body: some View {
    let peach = Color(red: 1, green: 0.67, blue: 0.51)
    let cream = Color(red: 1, green: 0.91, blue: 0.78)
    ZStack {
      Circle().fill(
        RadialGradient(
          colors: [peach.opacity(0.85), peach.opacity(0)],
          center: .center, startRadius: 8, endRadius: 20))
      Circle().fill(
        RadialGradient(
          colors: [
            peach, Color(red: 0.64, green: 0.28, blue: 0.41),
            Color(red: 0.25, green: 0.10, blue: 0.23),
          ],
          center: .bottomLeading, startRadius: 3, endRadius: 26)
      )
      .overlay(Circle().strokeBorder(cream.opacity(0.58), lineWidth: 0.8))
      .frame(width: 28, height: 28)
      // A four-point petal with a small orbiting seed.
      Path { p in
        p.move(to: CGPoint(x: 19, y: 11))
        p.addQuadCurve(to: CGPoint(x: 27, y: 20), control: CGPoint(x: 20, y: 19))
        p.addQuadCurve(to: CGPoint(x: 19, y: 29), control: CGPoint(x: 20, y: 21))
        p.addQuadCurve(to: CGPoint(x: 11, y: 20), control: CGPoint(x: 18, y: 21))
        p.addQuadCurve(to: CGPoint(x: 19, y: 11), control: CGPoint(x: 18, y: 19))
      }.fill(cream)
      Circle().fill(peach).frame(width: 3.5, height: 3.5).offset(x: 5, y: -6)
    }
    .frame(width: PresencePlacement.side, height: PresencePlacement.side)
    .overlay(alignment: .topTrailing) {
      if hasOffer {
        Image(systemName: "bookmark.fill").font(.system(size: 9, weight: .semibold))
          .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.19)).frame(width: 16, height: 16)
          .background(cream, in: Circle())
      }
    }
  }
}

enum PresencePlacement {
  static let side: CGFloat = 40

  static func quickFrame(at mark: CGRect, within visible: CGRect, expanded: Bool) -> CGRect? {
    let width: CGFloat = 384
    let height: CGFloat = expanded ? 310 : 112
    guard visible.width >= width, visible.height >= 310 else { return nil }
    let x = min(max(mark.minX, visible.minX), visible.maxX - width)
    let y = mark.maxY - visible.minY >= 310 ? mark.maxY - height : mark.minY
    return CGRect(
      x: x, y: min(max(y, visible.minY), visible.maxY - height), width: width, height: height)
  }

  static func frame(
    at cursor: CGPoint, displays: [(screen: CGRect, visible: CGRect)],
    current: CGRect? = nil
  ) -> CGRect? {
    guard let bounds = displays.first(where: { $0.screen.contains(cursor) })?.visible,
      bounds.width >= side, bounds.height >= side
    else { return nil }
    // Leave room to approach and click without pushing the mark away.
    if let current, bounds.contains(current),
      current.insetBy(dx: -48, dy: -48).contains(cursor)
    {
      return current
    }

    let gap: CGFloat = 16
    let x = cursor.x + gap + side <= bounds.maxX ? cursor.x + gap : cursor.x - gap - side
    let y = cursor.y - gap - side >= bounds.minY ? cursor.y - gap - side : cursor.y + gap
    return CGRect(
      x: min(max(x.rounded(), bounds.minX), bounds.maxX - side),
      y: min(max(y.rounded(), bounds.minY), bounds.maxY - side),
      width: side, height: side)
  }
}

private final class PresenceView: NSHostingView<PresenceMark> {
  var open: () -> Void = {}
  var dismiss: () -> Void = {}

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) { dismiss() } else { open() }
  }
  override func rightMouseDown(with event: NSEvent) { dismiss() }
}

private final class QuickPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  var dismiss: (() -> Void)?
  override func cancelOperation(_ sender: Any?) { dismiss?() }
  override func resignKey() {
    super.resignKey()
    dismiss?()
  }
}

@MainActor final class PresenceController {
  private var quick: QuickPanel?
  private var anchor = CGRect.zero
  var suspended = false {
    didSet { if suspended { panel?.orderOut(nil) } }
  }

  var hasOffer = false {
    didSet {
      guard oldValue != hasOffer else { return }
      (panel?.contentView as? PresenceView)?.rootView = PresenceMark(hasOffer: hasOffer)
      if !hasOffer { resizeQuick(expanded: false) }
    }
  }
  func present<Content: View>(_ content: Content, dismiss: @escaping () -> Void) -> Bool {
    guard quick == nil, let panel, let bounds = panel.screen?.visibleFrame,
      let frame = PresencePlacement.quickFrame(at: panel.frame, within: bounds, expanded: hasOffer)
    else { return false }
    anchor = panel.frame
    let window = QuickPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    quick = window
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.level = .floating
    window.hidesOnDeactivate = false
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
    let host = NSHostingView(rootView: content)
    host.sizingOptions = []
    window.contentView = host
    window.setFrame(frame, display: true)
    window.dismiss = dismiss
    panel.orderOut(nil)
    window.makeKeyAndOrderFront(nil)
    return true
  }

  func expandReply() { resizeQuick(expanded: true) }
  private func resizeQuick(expanded: Bool) {
    guard let quick, let bounds = quick.screen?.visibleFrame,
      let frame = PresencePlacement.quickFrame(at: anchor, within: bounds, expanded: expanded)
    else { return }
    quick.setFrame(frame, display: true)
  }

  func closeQuick() {
    quick?.dismiss = nil
    quick?.orderOut(nil)
    quick?.contentView = nil
    quick = nil
  }

  private let open: () -> Void
  private let onHide: () -> Void
  private var panel: NSPanel?
  private var tracking: Task<Void, Never>?

  init(open: @escaping () -> Void, hide: @escaping () -> Void) {
    self.open = open
    self.onHide = hide
  }

  func show() {
    guard tracking == nil else { return }
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let view = PresenceView(rootView: PresenceMark())
    view.open = open
    view.dismiss = { [weak self] in
      guard let self else { return }
      self.hide()
      self.onHide()
    }
    panel.contentView = view
    self.panel = panel
    tracking = Task { [weak self] in
      var previous: CGPoint?
      var delay = 80
      while !Task.isCancelled, self != nil {
        let cursor = NSEvent.mouseLocation
        self?.position(at: cursor)
        delay = cursor == previous ? min(delay * 2, 500) : 80
        previous = cursor
        try? await Task.sleep(for: .milliseconds(delay), tolerance: .milliseconds(delay / 5))
      }
    }
  }

  private func position(at cursor: CGPoint) {
    guard !suspended, quick == nil, let panel else { return }
    let displays = NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
    guard
      let target = PresencePlacement.frame(
        at: cursor, displays: displays,
        current: panel.isVisible ? panel.frame : nil)
    else {
      if panel.isVisible { panel.orderOut(nil) }
      return
    }
    if panel.frame != target { panel.setFrame(target, display: true) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }

  func hide() {
    closeQuick()
    tracking?.cancel()
    tracking = nil
    panel?.orderOut(nil)
    panel = nil
  }

  isolated deinit { hide() }
}
