import AppKit
import TouchBarPrivate

/// The Spaces of the display under the pointer, the one a trackpad swipe
/// switches, full-screen apps included.
enum Spaces {
  /// The Space showing, counted from the left, and how many there are.
  static func current() -> (index: Int, count: Int)? {
    layout().map { ($0.current, $0.ids.count) }
  }

  /// The Spaces of the display under the pointer.
  private struct Layout {
    /// Each Space's ManagedSpaceID, from the left.
    var ids: [Int]
    var types: [Int]
    var current: Int
  }

  private static func layout() -> Layout? {
    let displays = SBManagedDisplaySpaces()
    // With "Displays have separate Spaces" off there is one, called Main.
    let pointer = displays.count == 1 ? nil : pointerDisplay()
    for display in displays {
      guard displays.count == 1 || display["Display Identifier"] as? String == pointer,
        let spaces = display["Spaces"] as? [[String: Any]],
        let currentID = (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int
      else { continue }
      let ids = spaces.map { $0["ManagedSpaceID"] as? Int ?? -1 }
      guard let current = ids.firstIndex(of: currentID) else { continue }
      return Layout(ids: ids, types: spaces.map { $0["type"] as? Int ?? -1 }, current: current)
    }
    return nil
  }

  /// The swipes being posted, so a tap or swipe meanwhile is dropped: a
  /// swipe overlapping another makes the Dock move one Space too many.
  @MainActor private static var swiping: Task<Void, Never>?
  /// Where the last swipes were sent to, and when. For about a second the
  /// Spaces still read as the old one while the Dock settles, so a move
  /// soon after is counted from here.
  @MainActor private static var landed: (ids: [Int], index: Int, at: Date)?

  /// Where the Spaces stand, trusting a landing just sent over a stale read.
  @MainActor private static func now() -> Layout? {
    guard var now = layout() else { return nil }
    if let landed, landed.ids == now.ids, Date().timeIntervalSince(landed.at) < 1 { now.current = landed.index }
    return now
  }

  /// Shows the Space beside this one, as a trackpad swipe does but at
  /// once. Past either end the macOS 27 Dock can stick on a black screen,
  /// so the ends are walls.
  @MainActor
  static func step(right: Bool) {
    guard let now = now() else { return }
    let target = now.current + (right ? 1 : -1)
    guard now.ids.indices.contains(target) else { return }
    swipe(now, to: target)
  }

  /// Shows the Space `target` from the left: one instant swipe per Space
  /// between, 10 ms apart, so it takes a few tens of ms whatever the
  /// distance.
  @MainActor
  static func go(to target: Int) {
    guard let now = now(), now.ids.indices.contains(target), target != now.current else { return }
    swipe(now, to: target)
  }

  @MainActor private static func swipe(_ now: Layout, to target: Int) {
    guard swiping == nil else { return Log.write("spaces: -> \(target) dropped, still swiping") }
    Log.write("spaces: swipe \(now.current) -> \(target) types=\(now.types)")
    landed = (now.ids, target, Date())
    let right = target > now.current
    let count = abs(target - now.current)
    swiping = Task {
      for _ in 0..<count {
        await SpaceSwipe.post(right: right)
        if count > 1 { try? await Task.sleep(for: SpaceSwipe.phaseDelay) }
      }
      swiping = nil
    }
  }

  /// Mission Control: every Space along the top and the windows of this one
  /// spread out. Opened as an app, so it works whatever its shortcut is.
  static func missionControl() {
    NSWorkspace.shared.openApplication(
      at: URL(filePath: "/System/Applications/Mission Control.app"), configuration: NSWorkspace.OpenConfiguration())
  }

  /// Runs `action` once Mission Control is out of the way, closing it first
  /// if it shows. An app brought forward while it closes loses to the one
  /// that was in front before, so this waits until its shield is gone
  /// (about 0.6 s), giving up after 2 s.
  @MainActor
  static func leaveMissionControl(then action: @escaping @MainActor () -> Void) {
    guard missionControlShowing() else { return action() }
    missionControl()
    func wait(_ checks: Int) {
      guard missionControlShowing(), checks < 40 else { return action() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { wait(checks + 1) }
    }
    wait(0)
  }

  /// Whether Mission Control is showing: it covers the screen with a
  /// WindowManager shield one level below the Dock. Owners and levels need
  /// no Screen Recording permission, unlike window names.
  static func missionControlShowing() -> Bool {
    let shield = Int(CGWindowLevelForKey(.dockWindow)) - 1
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains {
      $0[kCGWindowOwnerName as String] as? String == "WindowManager" && $0[kCGWindowLayer as String] as? Int == shield
    }
  }

  private static func pointerDisplay() -> String? {
    let mouse = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
      let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
    else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
  }
}
