import AppKit
import ApplicationServices

/// Whether a Focus (Do Not Disturb, Sleep, …) is on, however it was turned
/// on: the bar's own button, Control Center, or a schedule.
///
/// macOS keeps the Focus state in a file that needs Full Disk Access, but
/// it also shows the Focus icon in the menu bar while a Focus is on, and
/// that icon can be seen through accessibility.
@MainActor
final class DNDWatcher {
  /// Nil while it cannot be told, so the button tracks its own taps.
  private(set) var on: Bool?

  func poll() {
    on = Self.focusIconShown()
  }

  private static func focusIconShown() -> Bool? {
    // Set to always show, the icon says nothing about the state.
    if UserDefaults(suiteName: "com.apple.controlcenter")?.bool(forKey: "NSStatusItem Visible FocusModes") == true {
      return nil
    }
    guard AXIsProcessTrusted(),
      let host = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first
    else { return nil }
    let app = AXUIElementCreateApplication(host.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let bar = element(app, kAXExtrasMenuBarAttribute) else { return nil }
    // Each icon sits in a group of its own.
    return children(bar).flatMap(children).contains {
      var value: CFTypeRef?
      AXUIElementCopyAttributeValue($0, "AXIdentifier" as CFString, &value)
      return value as? String == "com.apple.menuextra.focusmode"
    }
  }

  private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  private static func children(_ element: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
    return value as? [AXUIElement] ?? []
  }
}
