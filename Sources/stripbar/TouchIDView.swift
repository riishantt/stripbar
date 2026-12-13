import AppKit

/// A fingerprint, "Touch ID" and an arrow nudging right, toward the sensor
/// beside the bar, as the stock Touch Bar shows while a prompt waits for a
/// finger. It moves only while shown.
final class TouchIDView: NSStackView {
  static let width: CGFloat = 130

  private let arrow = NSImageView()

  init() {
    super.init(frame: .zero)
    let finger = NSImageView(
      image: NSImage(systemSymbolName: "touchid", accessibilityDescription: "Touch ID")!
        // The bar draws a tinted template white, so the red is in the image.
        .withSymbolConfiguration(.init(pointSize: 20, weight: .regular).applying(.init(paletteColors: [.systemRed])))!)
    let label = NSTextField(labelWithString: "Touch ID")
    label.font = .systemFont(ofSize: 14, weight: .medium)
    arrow.image = NSImage(systemSymbolName: "arrow.right", accessibilityDescription: nil)!
      .withSymbolConfiguration(.init(pointSize: 16, weight: .bold))
    arrow.wantsLayer = true
    setViews([finger, label, arrow], in: .trailing)
    spacing = 6
    widthAnchor.constraint(equalToConstant: Self.width).isActive = true
    isHidden = true
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override var isHidden: Bool {
    didSet {
      guard isHidden != oldValue else { return }
      guard !isHidden else {
        arrow.layer?.removeAnimation(forKey: "nudge")
        return
      }
      let nudge = CABasicAnimation(keyPath: "transform.translation.x")
      nudge.fromValue = -4
      nudge.toValue = 4
      nudge.duration = 0.5
      nudge.autoreverses = true
      nudge.repeatCount = .infinity
      nudge.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      arrow.layer?.add(nudge, forKey: "nudge")
    }
  }
}
