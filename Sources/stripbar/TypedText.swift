import AppKit
import Carbon.HIToolbox

/// What you have typed in a terminal since the cursor last moved any other
/// way. Terminals do not tell accessibility where their cursor is (Ghostty
/// reports it at 0 always), so the word being typed is taken from the keys.
@MainActor
final class TypedText {
  private(set) var text = ""
  /// Bundle ids it records in; keys in any other app clear it.
  var apps: Set<String> = []

  /// Keys that move the cursor or end the line, after which the text before
  /// the cursor is no longer what was typed.
  private static let resetKeys: Set<Int> = [
    kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape, kVK_Tab, kVK_ForwardDelete,
    kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
    kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown,
  ]

  init() {
    // Global monitors only see other apps' events, which is all that matters:
    // stripbar itself never has keyboard focus.
    NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      MainActor.assumeIsolated { self?.key(event) }
    }
    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      MainActor.assumeIsolated { self?.text = "" }
    }
  }

  func reset() { text = "" }

  /// Records a suggestion stripbar typed itself, since its own synthetic
  /// keys are skipped below.
  func replace(erase: Int, insert: String) {
    text = String(text.dropLast(erase)) + insert
  }

  private func key(_ event: NSEvent) {
    if event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return }
    guard apps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") else { return reset() }
    // Shortcuts (paste, switching tabs, word jumps) change the line unseen.
    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
      !Self.resetKeys.contains(Int(event.keyCode))
    else { return reset() }
    if event.keyCode == kVK_Delete {
      if !text.isEmpty { text.removeLast() }
      return
    }
    // Function keys arrive as private-use characters from U+F700.
    guard let characters = event.characters, !characters.isEmpty,
      characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 })
    else { return reset() }
    text = String((text + characters).suffix(200))
  }
}
