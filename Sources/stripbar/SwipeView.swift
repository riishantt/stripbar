import AppKit

/// The empty stretch between the left and right groups. It shows the time
/// and date over a countdown to midnight, with a dot for each page of the
/// bar, and a swipe across it turns the page. A hold makes swipes switch
/// Space instead, the time giving way to a number for each Space, the
/// current one lit; tap a number to go to that Space. A double tap
/// opens Mission Control.
///
/// Reads raw touches rather than a pan gesture recognizer: a fast flick
/// lifts off before the recognizer begins, so it never reports one.
final class SwipeView: NSView {
  /// Travel, in points, that swipes while the finger is still down.
  private static let distance: CGFloat = 24
  /// Shorter travel that still counts when the finger lifts: a flick.
  private static let flick: CGFloat = 10
  /// Seconds a still finger stays down to hold.
  private static let hold: TimeInterval = 0.5
  /// Seconds between two taps that make a double tap.
  private static let doubleTap: TimeInterval = 0.35

  private static func format(_ template: String) -> DateFormatter {
    let format = DateFormatter()
    format.setLocalizedDateFormatFromTemplate(template)
    return format
  }
  private static let timeFormat = format("jmm")
  private static let dateFormat = format("EEE d MMM")

  private let clock = DigitLabel(labelWithString: "")
  private let countdown = DigitLabel(labelWithString: "")
  /// The time and countdown, hidden while swipes switch Space.
  private var lines: NSStackView!
  private let numbers: SpaceNumbers
  private let page: Int
  private let pages: Int
  /// Whether a swipe switches Space rather than page.
  var swipesSpaces = false {
    didSet {
      lines.isHidden = swipesSpaces
      numbers.isHidden = !swipesSpaces
      showTime()
    }
  }
  /// The Space showing and how many there are, when known.
  var space: (index: Int, count: Int)? {
    didSet { numbers.space = space }
  }
  private let onSwipe: (Bool) -> Void
  private let onHold: () -> Void
  private let onDoubleTap: () -> Void
  private let onSpaceTap: (Int) -> Void
  private var start: CGFloat?
  /// One swipe turns once, however far it goes.
  private var fired = false
  private var holdTimer: Timer?
  /// When the last tap lifted, to tell a double tap.
  private var lastTap = Date.distantPast

  /// `atStart`: first on the bar, so the text sits at its left edge rather
  /// than in the middle of the free space.
  init(
    page: Int, of pages: Int, atStart: Bool, onSwipe: @escaping (_ left: Bool) -> Void,
    onHold: @escaping () -> Void, onDoubleTap: @escaping () -> Void, onSpaceTap: @escaping (_ index: Int) -> Void
  ) {
    self.page = page
    self.pages = pages
    self.onSwipe = onSwipe
    self.onHold = onHold
    self.onDoubleTap = onDoubleTap
    self.onSpaceTap = onSpaceTap
    numbers = SpaceNumbers(atStart: atStart)
    super.init(frame: .zero)

    // As large as two lines get in the bar's 30 points.
    clock.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
    countdown.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    countdown.textColor = .secondaryLabelColor
    for label in [clock, countdown] {
      label.alignment = atStart ? .left : .center
      label.lineBreakMode = .byTruncatingTail
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    let lines = NSStackView(views: [clock, countdown])
    self.lines = lines
    lines.orientation = .vertical
    lines.spacing = -3
    lines.alignment = atStart ? .leading : .centerX
    lines.translatesAutoresizingMaskIntoConstraints = false
    addSubview(lines)
    numbers.isHidden = true
    numbers.translatesAutoresizingMaskIntoConstraints = false
    addSubview(numbers)
    NSLayoutConstraint.activate([
      atStart ? lines.leadingAnchor.constraint(equalTo: leadingAnchor) : lines.centerXAnchor.constraint(equalTo: centerXAnchor),
      // Raised a little, as in TrackView: the bar's bottom edge clips.
      lines.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -2),
      lines.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
      numbers.leadingAnchor.constraint(equalTo: leadingAnchor),
      numbers.trailingAnchor.constraint(equalTo: trailingAnchor),
      numbers.topAnchor.constraint(equalTo: topAnchor),
      numbers.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    allowedTouchTypes = .direct
    showTime()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
      // The bar was rebuilt and this view let go.
      guard let self else { return timer.invalidate() }
      // Every page has one; only the one showing needs the time.
      MainActor.assumeIsolated { if !self.isHiddenOrHasHiddenAncestor { self.showTime() } }
    }
    // Fire on the second, so the countdown changes with the clock.
    timer.fireDate = Date(timeIntervalSinceReferenceDate: Date.timeIntervalSinceReferenceDate.rounded(.up))
    RunLoop.main.add(timer, forMode: .common)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  // Called too when an ancestor, the page's row, is unhidden.
  override func viewDidUnhide() {
    super.viewDidUnhide()
    showTime()
  }

  /// Touches on the labels belong to the swipe area.
  override func hitTest(_ point: NSPoint) -> NSView? {
    frame.contains(point) ? self : nil
  }

  private func showTime() {
    // Hidden behind the Space numbers.
    guard !swipesSpaces else { return }
    let now = Date()
    clock.stringValue = "\(Self.timeFormat.string(from: now)) · \(Self.dateFormat.string(from: now))"
    let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
    let left = Int(midnight.timeIntervalSince(now))
    countdown.stringValue = String(format: "%d:%02d:%02d left today", left / 3600, left / 60 % 60, left % 60) + marks
  }

  /// After the countdown, a dot for each page, the current one filled;
  /// nothing when there is one page.
  private var marks: String {
    guard pages > 1 else { return "" }
    // Thin spaces: beside the track the countdown has little room to spare.
    return " " + (0..<pages).map { $0 == page ? "●" : "○" }.joined(separator: "\u{2009}")
  }

  override func touchesBegan(with event: NSEvent) {
    start = event.touches(matching: .began, in: self).first?.location(in: self).x
    fired = false
    // The number under the finger lights up until it lifts or slides.
    numbers.pressed = swipesSpaces ? start.flatMap { numbers.index(at: convert(NSPoint(x: $0, y: 0), to: numbers).x) } : nil
    holdTimer?.invalidate()
    let timer = Timer(timeInterval: Self.hold, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.held() }
    }
    RunLoop.main.add(timer, forMode: .common)
    holdTimer = timer
  }

  override func touchesMoved(with event: NSEvent) {
    guard let travel = travel(event, .moved) else { return }
    // Sliding is the start of a swipe, not a hold or a tap.
    if abs(travel) >= Self.flick {
      stopHold()
      numbers.pressed = nil
    }
    if abs(travel) >= Self.distance { swipe(left: travel < 0) }
  }

  override func touchesEnded(with event: NSEvent) {
    stopHold()
    let pressed = numbers.pressed
    numbers.pressed = nil
    if let travel = travel(event, .ended) {
      if abs(travel) >= Self.flick {
        swipe(left: travel < 0)
      } else if !fired, let pressed {
        // A number goes at once, never waiting to pair into a double tap.
        lastTap = .distantPast
        onSpaceTap(pressed)
      } else if !fired {
        tapped()
      }
    }
    start = nil
  }

  override func touchesCancelled(with event: NSEvent) {
    stopHold()
    numbers.pressed = nil
    start = nil
  }

  private func travel(_ event: NSEvent, _ phase: NSTouch.Phase) -> CGFloat? {
    guard let start, let x = event.touches(matching: phase, in: self).first?.location(in: self).x else { return nil }
    return x - start
  }

  private func swipe(left: Bool) {
    guard !fired else { return }
    fired = true
    onSwipe(left)
  }

  private func held() {
    holdTimer = nil
    guard start != nil, !fired else { return }
    fired = true
    numbers.pressed = nil
    // A tap just before doesn't pair with the next one into a double tap.
    lastTap = .distantPast
    onHold()
  }

  private func stopHold() {
    holdTimer?.invalidate()
    holdTimer = nil
  }

  private func tapped() {
    let now = Date()
    // Fixed rather than the system's double-click speed, which can be as
    // slow as 5 s and pair taps that were never meant together.
    guard now.timeIntervalSince(lastTap) < Self.doubleTap else { return lastTap = now }
    lastTap = .distantPast
    onDoubleTap()
  }
}

/// A numbered key for each Space, 1 from the left, the one showing lit
/// in light grey. Drawn rather than made of buttons, so inside a swipe
/// area touches stay with the area and a swipe or hold can start on a
/// number. Given `onTap`, it stands on its own (the `spaces` item): as
/// wide as its keys, taking touches itself.
final class SpaceNumbers: NSView {
  private static let keyWidth: CGFloat = 34
  private static let keyGap: CGFloat = 5
  private static let font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)

  /// The width of `count` keys at full width.
  static func width(count: Int) -> CGFloat {
    CGFloat(count) * (keyWidth + keyGap) - keyGap
  }

  private let atStart: Bool
  private let onTap: ((Int) -> Void)?
  var space: (index: Int, count: Int)? {
    didSet {
      if space?.count != oldValue?.count, onTap != nil { invalidateIntrinsicContentSize() }
      if space?.index != oldValue?.index || space?.count != oldValue?.count { needsDisplay = true }
    }
  }
  /// The number a finger is on.
  var pressed: Int? {
    didSet { if pressed != oldValue { needsDisplay = true } }
  }

  init(atStart: Bool, onTap: ((_ index: Int) -> Void)? = nil) {
    self.atStart = atStart
    self.onTap = onTap
    super.init(frame: .zero)
    if onTap != nil {
      allowedTouchTypes = .direct
      setContentHuggingPriority(.required, for: .horizontal)
      setContentCompressionResistancePriority(.required, for: .horizontal)
    }
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override var intrinsicContentSize: NSSize {
    guard onTap != nil else { return super.intrinsicContentSize }
    return NSSize(width: Self.width(count: space?.count ?? 1), height: NSView.noIntrinsicMetric)
  }

  // On its own: the key a finger lands on fires when it lifts, unless the
  // finger slid off it first.
  override func touchesBegan(with event: NSEvent) {
    guard onTap != nil else { return super.touchesBegan(with: event) }
    pressed = event.touches(matching: .began, in: self).first.flatMap { index(at: $0.location(in: self).x) }
  }

  override func touchesMoved(with event: NSEvent) {
    guard onTap != nil else { return super.touchesMoved(with: event) }
    if let x = event.touches(matching: .moved, in: self).first?.location(in: self).x, index(at: x) != pressed {
      pressed = nil
    }
  }

  override func touchesEnded(with event: NSEvent) {
    guard let onTap else { return super.touchesEnded(with: event) }
    if let pressed { onTap(pressed) }
    pressed = nil
  }

  override func touchesCancelled(with event: NSEvent) {
    guard onTap != nil else { return super.touchesCancelled(with: event) }
    pressed = nil
  }

  /// The keys, narrower when they would not all fit at full width.
  private var keys: [NSRect] {
    let count = space?.count ?? 1
    let width = max(1, min(Self.keyWidth, (bounds.width + Self.keyGap) / CGFloat(count) - Self.keyGap))
    let total = CGFloat(count) * (width + Self.keyGap) - Self.keyGap
    let left = atStart ? 0 : ((bounds.width - total) / 2).rounded()
    // As tall as the bar's buttons, raised a little as the clock is.
    let height = min(26, bounds.height)
    let y = ((bounds.height - height) / 2).rounded() + 1
    return (0..<count).map { NSRect(x: left + CGFloat($0) * (width + Self.keyGap), y: y, width: width, height: height) }
  }

  /// The key under `x`, the gaps between counting with the nearer one.
  func index(at x: CGFloat) -> Int? {
    guard space != nil else { return nil }
    let keys = keys
    guard let first = keys.first, let last = keys.last,
      x >= first.minX - Self.keyGap, x <= last.maxX + Self.keyGap
    else { return nil }
    return keys.indices.min { abs(keys[$0].midX - x) < abs(keys[$1].midX - x) }
  }

  override func draw(_ dirtyRect: NSRect) {
    for (index, key) in keys.enumerated() {
      let current = index == space?.index
      let fill: NSColor =
        current ? NSColor(white: 1, alpha: 0.5) : index == pressed ? NSColor(white: 1, alpha: 0.3) : NSColor(white: 1, alpha: 0.14)
      fill.setFill()
      NSBezierPath(roundedRect: key, xRadius: 6, yRadius: 6).fill()
      let label = NSAttributedString(
        string: "\(index + 1)",
        attributes: [.font: Self.font, .foregroundColor: current ? NSColor.white : NSColor(white: 1, alpha: 0.85)])
      let size = label.size()
      label.draw(at: NSPoint(x: key.midX - size.width / 2, y: key.midY - size.height / 2))
    }
  }
}

/// A label sized by the shape of its text, every digit read as 0. AppKit
/// caches the size of each string a label measures, and a countdown that
/// changes each second would add one all day; with monospaced digits the
/// shape measures the same. Nor does a new value of the same shape lay the
/// bar out again, only redraw the label.
final class DigitLabel: NSTextField {
  private var measured: (shape: String, size: NSSize)?

  private var shape: String { String(stringValue.map { $0.isASCII && $0.isNumber ? "0" : $0 }) }

  override var font: NSFont? {
    // Before the setter, which invalidates the size.
    willSet { measured = nil }
  }

  override func invalidateIntrinsicContentSize() {
    if let measured, measured.shape == shape { return }
    super.invalidateIntrinsicContentSize()
  }

  override var intrinsicContentSize: NSSize {
    let shape = shape
    if let measured, measured.shape == shape { return measured.size }
    guard let probe = cell?.copy() as? NSCell else { return super.intrinsicContentSize }
    probe.stringValue = shape
    let size = probe.cellSize
    measured = (shape, size)
    return size
  }
}
