import AppKit
import ApplicationServices

enum FocusState: Equatable {
  /// No editable text has focus, or it is a password field.
  case other
  /// A text field has focus. The text before the caret is nil when the app
  /// does not expose it.
  case text(prefix: String?)
}

/// A dialog or sheet the front app is asking something with, such as
/// "Save changes?" with Cancel and Save.
struct Dialog {
  struct Button: Equatable {
    let title: String
    /// The one Return presses, drawn blue on screen.
    let isDefault: Bool
  }

  /// The question, when it has one; a save panel has only field labels.
  let message: String?
  /// Left to right, as on screen.
  let buttons: [Button]
  /// The buttons' elements, in the same order, to press them.
  let elements: [AXUIElement]
  /// It waits for a finger on Touch ID (not yet switched to the password).
  let touchID: Bool

  /// Same question and buttons, so the bar need not change.
  func looksLike(_ other: Dialog?) -> Bool {
    message == other?.message && buttons == other?.buttons && touchID == other?.touchID
  }
}

/// Reads the focused UI element of whatever app is in front.
@MainActor
final class FocusReader {
  /// How much text before the caret to read: enough context for the
  /// spell checker's next-word predictions.
  private static let window = 200
  /// The processes that ask for Touch ID or a password: coreautha for apps
  /// and sudo, SecurityAgent for admin rights. coreautha's prompt is a plain
  /// window whose buttons have only a description.
  private static let authAgents: Set<String> = ["com.apple.LocalAuthentication.UIAgent", "com.apple.SecurityAgent"]

  private var enabled: Set<pid_t> = []
  private var woken: [pid_t: Date] = [:]

  /// Electron and Chromium apps build their accessibility tree only when
  /// asked; without it their text fields look like plain windows.
  func enableAccessibility(of pid: pid_t) {
    guard enabled.insert(pid).inserted else { return }
    AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue)
  }

  func read(in pid: pid_t) -> FocusState {
    // Asked of the front app: the system-wide element fails to answer when
    // stripbar runs as a launched app rather than from a terminal.
    let app = AXUIElementCreateApplication(pid)
    // A hung app must not stall the Touch Bar.
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let element = element(app, kAXFocusedUIElementAttribute) ?? wakeWebContent(app, pid) else {
      return .other
    }
    // Never read a password field.
    if string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { return .other }
    guard isEditable(element) else { return .other }
    return .text(prefix: prefix(of: element))
  }

  /// The dialog or sheet in front, if the app is showing one: a sheet, or a
  /// dialog window that is modal or has a default or cancel button, which
  /// leaves out panels such as a Settings window.
  func dialog(in pid: pid_t) -> Dialog? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
    let authAgent = Self.authAgents.contains(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "")
    let panel: AXUIElement
    if authAgent {
      panel = window
    } else if string(window, kAXRoleAttribute) == kAXSheetRole {
      panel = window
    } else if let sheet = children(window).first(where: { string($0, kAXRoleAttribute) == kAXSheetRole }) {
      // Before macOS 26 a sheet was a child of the window it hangs from.
      panel = sheet
    } else if [kAXDialogSubrole, kAXSystemDialogSubrole].contains(string(window, kAXSubroleAttribute)),
      flag(window, kAXModalAttribute) || element(window, kAXDefaultButtonAttribute) != nil
        || element(window, kAXCancelButtonAttribute) != nil
    {
      panel = window
    } else {
      return nil
    }

    var found: [(button: AXUIElement, title: String, x: CGFloat)] = []
    var message: String?
    var touchID = false
    var budget = 300
    func title(of button: AXUIElement) -> String? {
      if let title = string(button, kAXTitleAttribute), !title.isEmpty { return title }
      // Elsewhere a button with only a description is an icon, such as Help.
      guard authAgent, let label = string(button, kAXDescriptionAttribute), !label.isEmpty else { return nil }
      return label
    }
    func walk(_ node: AXUIElement, depth: Int) {
      budget -= 1
      let role = string(node, kAXRoleAttribute)
      if role == kAXButtonRole, let title = title(of: node), flag(node, kAXEnabledAttribute) {
        found.append((node, title, position(of: node).x))
      } else if role == kAXImageRole, authAgent,
        string(node, "AXIdentifier") == "touchid"
          || string(node, kAXDescriptionAttribute)?.caseInsensitiveCompare("Touch ID") == .orderedSame
      {
        // The fingerprint, gone once "Use Password…" is chosen.
        touchID = true
      } else if role == kAXStaticTextRole, message == nil, let text = string(node, kAXValueAttribute),
        // Field labels such as "Save As:" are not the question.
        !text.isEmpty, !text.hasSuffix(":")
      {
        message = text
      }
      // A save panel's file list holds no answers to the question.
      let lists: Set<String> = [kAXOutlineRole, kAXTableRole, kAXBrowserRole, kAXListRole, kAXScrollAreaRole]
      guard depth < 6, budget > 0, !lists.contains(role ?? "") else { return }
      for child in children(node) { walk(child, depth: depth + 1) }
    }
    walk(panel, depth: 0)
    guard !found.isEmpty else { return nil }
    found.sort { $0.x < $1.x }

    let preferred = element(panel, kAXDefaultButtonAttribute)
    return Dialog(
      message: message,
      buttons: found.map { entry in
        Dialog.Button(title: entry.title, isDefault: preferred.map { CFEqual($0, entry.button) } ?? false)
      },
      elements: found.map(\.button),
      touchID: touchID)
  }

  /// Chromium browsers (Brave, Chrome, Helium) report no focused element
  /// inside a web page until a client has walked down to the page's web
  /// area; after that walk they answer as usual. Walked at most every 10 s
  /// per app, since an app with nothing focused looks the same.
  private func wakeWebContent(_ app: AXUIElement, _ pid: pid_t) -> AXUIElement? {
    let now = Date()
    guard now.timeIntervalSince(woken[pid] ?? .distantPast) > 10,
      let window = element(app, kAXFocusedWindowAttribute)
    else { return nil }
    woken[pid] = now
    var budget = 400
    func walk(_ node: AXUIElement, depth: Int) -> Bool {
      budget -= 1
      if string(node, kAXRoleAttribute) == "AXWebArea" { return true }
      guard depth < 14, budget > 0 else { return false }
      var children: CFTypeRef?
      AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &children)
      return (children as? [AXUIElement] ?? []).contains { walk($0, depth: depth + 1) }
    }
    guard walk(window, depth: 0) else { return nil }
    return element(app, kAXFocusedUIElementAttribute)
  }

  private func isEditable(_ element: AXUIElement) -> Bool {
    let role = string(element, kAXRoleAttribute)
    if role == kAXTextFieldRole || role == kAXComboBoxRole { return true }
    var settable: DarwinBoolean = false
    AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable)
    // A read-only text view is an AXTextArea too, but its value is not settable.
    return settable.boolValue && (role == kAXTextAreaRole || caret(of: element) != nil)
  }

  private func caret(of element: AXUIElement) -> CFRange? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXValueGetTypeID()
    else { return nil }
    var range = CFRange()
    return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
  }

  private func prefix(of element: AXUIElement) -> String? {
    guard let range = caret(of: element) else { return nil }
    // With a selection there is no word being typed.
    guard range.length == 0 else { return "" }
    // Nothing before the caret. An empty WhatsApp field has no value at all
    // rather than an empty one, which would read as hidden text.
    guard range.location > 0 else { return "" }
    let start = max(0, range.location - Self.window)
    var wanted = CFRange(location: start, length: range.location - start)
    var text: String?
    var result: CFTypeRef?
    if let param = AXValueCreate(.cfRange, &wanted),
      AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, param, &result) == .success
    {
      text = result as? String
    } else if let whole = string(element, kAXValueAttribute) as NSString?, range.location <= whole.length {
      text = whole.substring(with: NSRange(location: start, length: range.location - start))
    }
    guard var text else { return nil }
    // The window may start inside a word; drop that fragment.
    if start > 0, let cut = text.firstIndex(where: \.isWhitespace) { text = String(text[cut...]) }
    return text
  }

  private func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  private func children(_ element: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
    return value as? [AXUIElement] ?? []
  }

  private func flag(_ element: AXUIElement, _ attribute: String) -> Bool {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (value as? Bool) ?? false
  }

  private func position(of element: AXUIElement) -> CGPoint {
    var value: CFTypeRef?
    var point = CGPoint.zero
    if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success, let value,
      CFGetTypeID(value) == AXValueGetTypeID()
    {
      AXValueGetValue(value as! AXValue, .cgPoint, &point)
    }
    return point
  }

  private func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value as? String
  }
}
