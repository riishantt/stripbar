import AppKit

/// One agent's logo, animated while the agent works: star-shaped logos
/// (Claude, Droid) spin like Claude Code's own spinner, the rest pulse.
final class AgentView: NSView {
  private static let spinning: Set<String> = ["claude", "droid"]

  private let logo = CALayer()
  private let badge = NSTextField(labelWithString: "")
  private(set) var agent: Agent
  private let onTap: () -> Void

  init(agent: Agent, width: CGFloat, onTap: @escaping () -> Void) {
    self.agent = agent
    self.onTap = onTap
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 6
    widthAnchor.constraint(equalToConstant: width).isActive = true

    if let image = agent.harness.logo {
      logo.contents = image
      logo.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
      layer?.addSublayer(logo)
    } else {
      badge.stringValue = agent.harness.badge
      badge.font = .systemFont(ofSize: 14, weight: .semibold)
      badge.translatesAutoresizingMaskIntoConstraints = false
      addSubview(badge)
      badge.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
      badge.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
    }
    show(busy: agent.busy)

    let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
    tap.allowedTouchTypes = .direct
    addGestureRecognizer(tap)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  override func layout() {
    super.layout()
    // Positioned by its centre, so it spins in place.
    logo.position = CGPoint(x: bounds.midX, y: bounds.midY)
  }

  /// Starts or stops the animation for an agent that began or stopped
  /// working, keeping the view, which changes this often.
  func show(busy: Bool) {
    agent.busy = busy
    layer?.backgroundColor = NSColor(white: 1, alpha: busy ? 0.22 : 0.12).cgColor
    let target = logo.contents == nil ? badge.layer : logo
    if busy { animate(spin: Self.spinning.contains(agent.harness.name)) } else { target?.removeAnimation(forKey: "working") }
  }

  private func animate(spin: Bool) {
    let target = logo.contents == nil ? badge.layer : logo
    guard target?.animation(forKey: "working") == nil else { return }
    if spin {
      let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
      rotation.fromValue = 0
      rotation.toValue = -2 * Double.pi
      rotation.duration = 1.6
      rotation.repeatCount = .infinity
      target?.add(rotation, forKey: "working")
    } else {
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.fromValue = 1
      pulse.toValue = 0.3
      pulse.duration = 0.7
      pulse.autoreverses = true
      pulse.repeatCount = .infinity
      target?.add(pulse, forKey: "working")
    }
  }

  @objc private func tapped() { onTap() }
}
