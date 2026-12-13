import AppKit

/// Album art beside the title and artist on two lines. A button's title
/// cannot fit two lines in the bar's 30 points, so this lays them out itself.
final class TrackView: NSView {
  private let art = NSImageView()
  private let title = NSTextField(labelWithString: "")
  private let artist = NSTextField(labelWithString: "")
  private let onTap: () -> Void

  init(width: CGFloat, onTap: @escaping () -> Void) {
    self.onTap = onTap
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor

    title.font = .systemFont(ofSize: 11, weight: .semibold)
    artist.font = .systemFont(ofSize: 9.5)
    artist.textColor = .secondaryLabelColor
    for label in [title, artist] {
      label.lineBreakMode = .byTruncatingTail
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    let lines = NSStackView(views: [title, artist])
    lines.orientation = .vertical
    lines.alignment = .leading
    lines.spacing = -1
    let row = NSStackView(views: [art, lines])
    row.spacing = 6
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: width),
      art.widthAnchor.constraint(equalToConstant: 24),
      art.heightAnchor.constraint(equalToConstant: 24),
      row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
      // Raised a little: the bar's rounded bottom edge clips the artist line.
      row.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -2),
    ])

    let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
    tap.allowedTouchTypes = .direct
    addGestureRecognizer(tap)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// With nothing playing the view hides and takes no room.
  func show(_ track: Track?, art image: NSImage?) {
    isHidden = track == nil
    guard let track else { return }
    title.stringValue = track.title
    artist.stringValue = track.artist
    art.image = image.map { StripBar.rounded($0, side: 24) }
    alphaValue = track.playing ? 1 : 0.55
  }

  @objc private func tapped() { onTap() }
}
