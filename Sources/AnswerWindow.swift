import SwiftUI

private struct PanelHandle: NSViewRepresentable {
  let resize: Bool
  func makeNSView(context: Context) -> HandleView {
    let v = HandleView()
    v.resize = resize
    return v
  }
  func updateNSView(_ nsView: HandleView, context: Context) {}

  final class HandleView: NSView {
    var resize = false
    private var origin = NSPoint.zero
    private var initial = NSRect.zero
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() {
      addCursorRect(bounds, cursor: resize ? .resizeLeftRight : .openHand)
    }
    override func mouseDown(with event: NSEvent) {
      guard let window else { return }
      if !resize {
        window.performDrag(with: event)
        return
      }
      initial = window.frame
      origin = NSEvent.mouseLocation
    }
    override func mouseDragged(with event: NSEvent) {
      guard resize, let window, let screen = window.screen else { return }
      let next = resizedAnswerFrame(initial, from: origin, to: NSEvent.mouseLocation, screen: screen.visibleFrame)
      rememberAnswerWidth(next.width)
      window.setFrame(next, display: true)
    }
    override func mouseUp(with event: NSEvent) {
      window?.saveFrame(usingName: "RelayFloatingAnswer38")
    }
  }
}

func resizedAnswerFrame(_ initial: CGRect, from: CGPoint, to: CGPoint, screen: CGRect) -> CGRect {
  let width = max(420, min(initial.width + to.x - from.x, screen.maxX - initial.minX - 6))
  let height = initial.height
  return CGRect(x: initial.minX, y: initial.maxY - height, width: width, height: height)
}

struct AnswerContent: View {
  @ObservedObject var s: Session
  let floating: Bool
  var fit: ((CGSize) -> Void)? = nil
  @AppStorage("floatingFont") var floatingFont = 23.0
  @AppStorage("answerFont") var answerFont = 19.0
  @AppStorage("overlayBackground") var background = 0.90
  var body: some View {
    ScrollView {
      if let turn = s.turns.first(where: { $0.id == s.pinned }) {
        VStack(alignment: .leading, spacing: 9) {
          let lines = turn.coachingText.components(separatedBy: "\n").filter { !$0.isEmpty }
          let bullets = lines.filter { $0.hasPrefix("• ") }
          ForEach(Array(bullets.enumerated()), id: \.offset) { _, bullet in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text("•").foregroundStyle(.mint)
              Self.formatted(String(bullet.dropFirst(2)), bullet: true)
            }
          }
          if let saved = turn.savedAnswer { Text(verbatim: saved) }
          if turn.busy && turn.coachingText.isEmpty && turn.savedAnswer == nil {
            ProgressView().controlSize(.small)
          }
          ForEach(Array(lines.filter { !$0.hasPrefix("• ") }.enumerated()), id: \.offset) { _, line in
            if !line.isEmpty { Self.formatted(line) }
          }
        }.font(.system(size: floating ? floatingFont : answerFont))
          .lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.trailing, floating ? 28 : 0)
          .padding(floating ? 20 : 14).textSelection(.enabled)
          .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            fit?(size)
          }
      }
    }.id(s.answerRevision)
      .background(Color(red: 0.08, green: 0.10, blue: 0.13).opacity(floating ? background : 1))
      .clipShape(RoundedRectangle(cornerRadius: floating ? 16 : 0))
      .overlay { if floating { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.22)) } }
      .overlay(alignment: .top) {
        if floating {
          Capsule().fill(.white.opacity(0.52)).frame(width: 46, height: 4)
            .frame(maxWidth: .infinity).frame(height: 20)
            .overlay { PanelHandle(resize: false).help("Drag to move") }
            .padding(.horizontal, 46)
        }
      }
      .overlay(alignment: .bottomTrailing) {
        if floating {
          Image(systemName: "arrow.left.and.right").font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white.opacity(0.8)).frame(width: 32, height: 32)
            .overlay { PanelHandle(resize: true).help("Drag to change width") }
            .padding(5)
        }
      }
      .overlay(alignment: .topTrailing) {
        if floating {
          Button { s.dismissed = true } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
              .foregroundStyle(.white).frame(width: 28, height: 28)
              .background(.white.opacity(0.16), in: Circle()).contentShape(Circle())
          }.buttonStyle(.plain).accessibilityLabel("Close answer").help("Close answer")
            .padding(9)
        }
      }
      .preferredColorScheme(.dark)
  }

  static func formatted(_ line: String, bullet: Bool = false) -> Text {
    Text(highlightedAnswer(line, bullet: bullet))
  }
}

func highlightedAnswer(_ line: String, bullet: Bool) -> AttributedString {
  func short(_ phrase: String) -> Bool {
    let count = phrase.split(whereSeparator: { $0.isWhitespace }).count
    return (1...3).contains(count) && phrase.count <= 40
  }
  let plain = line.replacingOccurrences(of: "**", with: "")
  if bullet {
    var result = AttributedString(plain)
    if let split = plain.range(of: " — "), short(String(plain[..<split.lowerBound])),
       let separator = result.range(of: " — ") {
      result[result.startIndex..<separator.lowerBound].foregroundColor = .mint
    }
    return result
  }
  var result = AttributedString()
  let parts = line.components(separatedBy: "**")
  var remaining = 2
  for (index, part) in parts.enumerated() {
    var fragment = AttributedString(part)
    if index % 2 == 1 && index + 1 < parts.count && remaining > 0 && short(part) {
      fragment.foregroundColor = .mint
      remaining -= 1
    }
    result.append(fragment)
  }
  return result

}

func fittedAnswerFrame(_ current: CGRect, height: CGFloat, screen: CGRect) -> CGRect {
  let area = screen.insetBy(dx: 6, dy: 6)
  let h = min(area.height, max(100, ceil(height) + 2))
  let w = min(area.width, max(420, current.width))
  let x = min(max(current.minX, area.minX), area.maxX - w)
  let top = min(max(current.maxY, area.minY + h), area.maxY)
  return CGRect(x: x, y: top - h, width: w, height: h)
}

func rememberAnswerWidth(_ width: CGFloat, defaults: UserDefaults = .standard) {
  defaults.set(Double(width), forKey: "answerWidth38")
}

func responseFrame(_ frame: CGRect, contentHeight: CGFloat, screen: CGRect,
                   defaults: UserDefaults = .standard) -> CGRect {
  var base = frame
  let width = defaults.double(forKey: "answerWidth38")
  if width >= 420 { base.size.width = width }
  return fittedAnswerFrame(base, height: contentHeight, screen: screen)
}

@MainActor final class AnswerWindow: NSObject, ObservableObject, NSWindowDelegate {
  private var measuredHeight: CGFloat = 208

  func windowDidEndLiveResize(_ notification: Notification) {
    guard let p = panel else { return }
    rememberAnswerWidth(p.frame.width)
    if let screen = p.screen { adjust(p, screen: screen.visibleFrame) }
    p.saveFrame(usingName: "RelayFloatingAnswer38")
  }
  private func adjust(_ p: NSPanel, screen: CGRect) {
    guard !p.inLiveResize else { return }
    let target = responseFrame(p.frame, contentHeight: measuredHeight, screen: screen)
    if p.frame != target { p.setFrame(target, display: true) }
  }
  private var panel: NSPanel?
  func hide() { panel?.orderOut(nil) }

  func update(_ s: Session) {
    guard s.floating, s.pinned != nil, !s.dismissed, !s.preferencesOpen else { hide(); return }
    if let panel {
      if let screen = panel.screen ?? NSScreen.main { adjust(panel, screen: screen.visibleFrame) }
      panel.orderFrontRegardless()
      return
    }
    let screen = NSApp.mainWindow?.screen ?? NSScreen.main
    let bounds = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    let width = min(bounds.width * 0.67, 920)
    let frame = NSRect(x: bounds.midX - width/2, y: bounds.maxY - 222, width: width, height: 210)
    let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable],
                    backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false
    p.isFloatingPanel = true
    p.level = .floating
    p.hidesOnDeactivate = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.isOpaque = false
    p.backgroundColor = .clear
    p.isMovableByWindowBackground = true
    p.hasShadow = true
    p.minSize = NSSize(width: 420, height: 100)
    let host = NSHostingView(rootView: AnswerContent(s: s, floating: true, fit: { [weak self, weak p] size in
      DispatchQueue.main.async {
        guard let self, let p, size.height > 0 else { return }
        self.measuredHeight = size.height
        self.adjust(p, screen: p.screen?.visibleFrame ?? bounds)
      }
    }))
    host.sizingOptions = []
    p.contentView = host
    p.setFrame(frame, display: false)
    p.setFrameAutosaveName("RelayFloatingAnswer38")
    if !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(p.frame).width > 100 && $0.visibleFrame.intersection(p.frame).height > 60 }) {
      p.setFrame(frame, display: false)
    }
    panel = p
    p.delegate = self
    p.minSize = NSSize(width: 420, height: 100)
    adjust(p, screen: p.screen?.visibleFrame ?? bounds)
    p.orderFrontRegardless()
  }
}

@MainActor func testDisplay() {
  _ = NSApplication.shared
  let defaults = UserDefaults.standard
  let previous = defaults.object(forKey: "relayFloating")
  defer { defaults.set(previous, forKey: "relayFloating") }
  let s = Session()
  let overlay = AnswerWindow()
  s.floating = false
  s.sample()
  s.pinned = s.turns.first?.id
  let id = s.pinned
  let mode = s.options.mode
  let count = s.turns.count
  let view = NSHostingView(rootView: Dashboard(s: s))
  view.frame = NSRect(x: 0, y: 0, width: 440, height: 720)
  view.layoutSubtreeIfNeeded()
  s.floating = true
  overlay.update(s)
  guard let panel = NSApp.windows.first(where: { $0.frameAutosaveName == "RelayFloatingAnswer38" }) else {
    fatalError("Missing answer panel")
  }
  precondition(panel.isVisible && !panel.isKeyWindow && panel.styleMask.contains(.nonactivatingPanel))
  precondition(Session().floating)
  s.dismissed = true
  overlay.update(s)
  precondition(!panel.isVisible && s.turns.count == count)
  s.floating = false
  overlay.update(s)
  precondition(!panel.isVisible && !s.dismissed && s.pinned == id && s.options.mode == mode)
  precondition(!Session().floating)
  print("PASS preview, floating panel, focus, dismissal, persistence and in-app switch")
}
