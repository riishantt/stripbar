import AppKit

/// A button that acts as soon as it is touched and keeps acting while the
/// finger stays on it, as the keyboard's volume and brightness keys do.
///
/// Handles the touches itself: NSButton acts only when the finger lifts.
final class RepeatButton: NSButton {
  /// The wait before the first repeat, then the time between repeats.
  private static let delay: TimeInterval = 0.35
  private static let interval: TimeInterval = 0.1
  /// A lost touch end never leaves it going: 16 steps cover volume or
  /// brightness from end to end, so this is plenty.
  private static let maxRepeats = 30

  private let onPress: () -> Void
  private var timer: Timer?
  private var repeats = 0

  init(image: NSImage, onPress: @escaping () -> Void) {
    self.onPress = onPress
    super.init(frame: .zero)
    self.image = image
    imagePosition = .imageOnly
    bezelStyle = .push
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func touchesBegan(with event: NSEvent) {
    stop()
    highlight(true)
    onPress()
    repeats = 0
    let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] timer in
      guard self != nil else { return timer.invalidate() }
      MainActor.assumeIsolated { self?.step() }
    }
    timer.fireDate = Date(timeIntervalSinceNow: Self.delay)
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func step() {
    repeats += 1
    // The bar was rebuilt under the finger, or the touch's end got lost.
    guard window != nil, repeats <= Self.maxRepeats else { return stop() }
    onPress()
  }

  override func touchesEnded(with event: NSEvent) { stop() }

  override func touchesCancelled(with event: NSEvent) { stop() }

  private func stop() {
    timer?.invalidate()
    timer = nil
    highlight(false)
  }
}
