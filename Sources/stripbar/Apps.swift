import AppKit

/// The apps open in the Dock, in the order they were dragged into on the
/// bar, then the rest in the order they were launched, and which one is in
/// front.
@MainActor
final class AppsWatcher {
  var onChange: (() -> Void)?
  private(set) var apps: [NSRunningApplication] = []
  private(set) var front: pid_t?
  /// Every app ever dragged, closed ones too, so each comes back to its
  /// place when opened again. Kept across launches.
  private var order = UserDefaults.standard.stringArray(forKey: "appOrder") ?? []

  func start() {
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
      NSWorkspace.didActivateApplicationNotification,
    ] {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.update() }
      }
    }
    update()
  }

  private func update() {
    let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    let rank = { (app: NSRunningApplication) in self.order.firstIndex(of: Self.key(app)) ?? self.order.count }
    let apps = running.enumerated()
      .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    guard apps.map(\.processIdentifier) != self.apps.map(\.processIdentifier) || front != self.front else { return }
    self.apps = apps
    self.front = front
    onChange?()
  }

  /// Puts the open apps in the order given, as dragged on the bar. Closed
  /// apps keep their places among them.
  func arrange(_ apps: [NSRunningApplication]) {
    var seen = Set<String>()
    let keys = apps.map(Self.key).filter { seen.insert($0).inserted }
    // The open apps take the places they held between them, in their new order.
    var next = keys.makeIterator()
    order = (order + keys.filter { !order.contains($0) }).map { seen.contains($0) ? next.next()! : $0 }
    UserDefaults.standard.set(order, forKey: "appOrder")
    update()
  }

  private static func key(_ app: NSRunningApplication) -> String {
    app.bundleIdentifier ?? app.bundleURL?.path ?? "\(app.processIdentifier)"
  }

  /// Brings the app forward as clicking it in the Dock does: unhidden, and
  /// with a new window if it has none open.
  func open(_ app: NSRunningApplication) {
    guard let url = app.bundleURL else {
      app.activate()
      return
    }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }
}

/// The open apps' icons, centred between the items on either side, and
/// as many as fit. The app in front is lit. Hold an icon and
/// it lifts, to be dragged to another place among them.
///
/// Reads raw touches rather than letting the buttons have them, as
/// SwipeView does, so one touch can be a tap, a hold or a drag.
final class AppsView: NSView {
  private static let spacing: CGFloat = 6
  /// Seconds a finger stays on an icon before it lifts.
  private static let hold: TimeInterval = 0.4
  /// Travel, in points, before the hold that lets go of the icon instead.
  private static let slop: CGFloat = 10

  private let width: CGFloat
  private let onTap: (NSRunningApplication) -> Void
  /// The icons were dragged into a new order.
  private let onMove: ([NSRunningApplication]) -> Void
  private var apps: [NSRunningApplication] = []
  private var front: pid_t?
  private var buttons: [NSButton] = []
  /// Where each icon goes, left to right, and how many of them fit.
  private var slots: [CGFloat] = []
  private var shown = 0
  /// The icon under the finger, and how far into it the finger came down.
  private var touched: (index: Int, start: CGFloat, grab: CGFloat)?
  private var holdTimer: Timer?
  /// Once the icon lifts, the icons' order, as indexes into `buttons`.
  private var order: [Int]?
  /// Apps that changed under the finger, shown once it lifts.
  private var pending: (apps: [NSRunningApplication], front: pid_t?)?

  init(
    width: CGFloat, onTap: @escaping (NSRunningApplication) -> Void,
    onMove: @escaping ([NSRunningApplication]) -> Void
  ) {
    self.width = width
    self.onTap = onTap
    self.onMove = onMove
    super.init(frame: .zero)
    allowedTouchTypes = .direct
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func show(_ apps: [NSRunningApplication], front: pid_t?) {
    // Rebuilding would pull the icon from under the finger.
    guard touched == nil else { return pending = (apps, front) }
    let same = apps == self.apps && buttons.count == apps.count
    self.apps = apps
    self.front = front
    // Most changes are only another app in front: light it, keep the rest.
    if same {
      for (app, button) in zip(apps, buttons) { light(button, app.processIdentifier == front) }
      // A dropped icon goes back to its slot.
      needsLayout = true
      return
    }
    for button in buttons { button.removeFromSuperview() }
    icons = icons.filter { pid in apps.contains { $0.processIdentifier == pid.key } }
    buttons = apps.map { app in
      let button = NSButton(image: icon(of: app), target: nil, action: nil)
      light(button, app.processIdentifier == front)
      addSubview(button)
      return button
    }
    needsLayout = true
  }

  /// Each app's icon at the bar's size, made once while the app runs.
  private var icons: [pid_t: NSImage] = [:]

  private func icon(of app: NSRunningApplication) -> NSImage {
    if let icon = icons[app.processIdentifier] { return icon }
    let icon = app.icon?.copy() as? NSImage ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    icon.size = NSSize(width: 24, height: 24)
    icons[app.processIdentifier] = icon
    return icon
  }

  private func light(_ button: NSButton, _ front: Bool) {
    button.bezelColor = front ? NSColor(white: 1, alpha: 0.35) : nil
  }

  override func layout() {
    super.layout()
    let step = width + Self.spacing
    shown = min(buttons.count, Int((bounds.width + Self.spacing) / step))
    let used = CGFloat(shown) * step - Self.spacing
    // Centred in their own room, so the gap to the items on either side
    // stays equal however many Space numbers there are.
    let start = max(0, (bounds.width - used) / 2)
    slots = buttons.indices.map { start + CGFloat($0) * step }
    let lifted = order != nil ? touched?.index : nil
    for (slot, index) in (order ?? Array(buttons.indices)).enumerated() {
      let button = buttons[index]
      button.isHidden = slot >= shown
      // The lifted icon stays under the finger.
      button.frame = NSRect(
        x: index == lifted ? button.frame.minX : slots[slot], y: 0, width: width, height: bounds.height)
    }
  }

  /// Touches anywhere on the icons belong to this view.
  override func hitTest(_ point: NSPoint) -> NSView? {
    frame.contains(point) ? self : nil
  }

  override func touchesBegan(with event: NSEvent) {
    guard touched == nil, let x = location(event, .began),
      let index = buttons.indices.first(where: { !buttons[$0].isHidden && buttons[$0].frame.minX...buttons[$0].frame.maxX ~= x })
    else { return }
    touched = (index, x, x - buttons[index].frame.minX)
    buttons[index].highlight(true)
    let timer = Timer(timeInterval: Self.hold, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.lift() }
    }
    RunLoop.main.add(timer, forMode: .common)
    holdTimer = timer
  }

  override func touchesMoved(with event: NSEvent) {
    guard let touched, let x = location(event, .moved) else { return }
    if order != nil { return drag(to: x) }
    // A slide before the hold is neither a tap nor a drag.
    if abs(x - touched.start) > Self.slop { finish(tapped: false) }
  }

  override func touchesEnded(with event: NSEvent) {
    guard let touched else { return }
    let x = location(event, .ended)
    let frame = buttons[touched.index].frame
    finish(tapped: order == nil && x.map { frame.minX...frame.maxX ~= $0 } == true)
  }

  override func touchesCancelled(with event: NSEvent) {
    finish(tapped: false)
  }

  private func location(_ event: NSEvent, _ phase: NSTouch.Phase) -> CGFloat? {
    event.touches(matching: phase, in: self).first?.location(in: self).x
  }

  /// The held icon lifts: lit, above the rest, and free to drag.
  private func lift() {
    holdTimer = nil
    guard let touched, window != nil else { return }
    order = Array(buttons.indices)
    let button = buttons[touched.index]
    button.highlight(false)
    button.bezelColor = NSColor(white: 1, alpha: 0.6)
    // Above its neighbours as it passes over them.
    addSubview(button, positioned: .above, relativeTo: nil)
  }

  /// Moves the lifted icon with the finger, within the icons shown, and the
  /// others aside to leave a gap where it would land.
  private func drag(to x: CGFloat) {
    guard let touched, var order, shown > 0 else { return }
    let button = buttons[touched.index]
    let left = min(max(x - touched.grab, slots[0]), slots[shown - 1])
    button.frame.origin.x = left
    let target = Int(((left - slots[0]) / (width + Self.spacing)).rounded())
    guard let from = order.firstIndex(of: touched.index), from != target else { return }
    order.remove(at: from)
    order.insert(touched.index, at: target)
    self.order = order
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.15
      for (slot, index) in order.enumerated() where index != touched.index {
        buttons[index].animator().frame.origin.x = slots[slot]
      }
    }
  }

  /// Lets go of the icon: dropped in the gap if lifted, opened if tapped.
  private func finish(tapped: Bool) {
    holdTimer?.invalidate()
    holdTimer = nil
    guard let touched else { return }
    let moved = order.flatMap { $0 == Array(buttons.indices) ? nil : $0.map { apps[$0] } }
    let app = apps[touched.index]
    self.touched = nil
    order = nil
    // Back to how the icons look at rest, with anything that changed meanwhile.
    show(pending?.apps ?? apps, front: pending.map(\.front) ?? front)
    pending = nil
    if let moved { onMove(moved) }
    if tapped { onTap(app) }
  }
}
