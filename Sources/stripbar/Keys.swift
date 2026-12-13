import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// Synthetic key presses. Posting events needs the Accessibility grant.
@MainActor
enum Keys {
  /// A media key (NX_KEYTYPE_*), sent the way the keyboard's own top row
  /// sends it, so macOS shows its volume and brightness HUD and the app
  /// that is playing gets play/pause.
  static func media(_ key: Int32) {
    for down in [true, false] {
      let state = down ? 0xA : 0xB
      let event = NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
        timestamp: 0, windowNumber: 0, context: nil,
        subtype: 8, data1: Int(key) << 16 | state << 8, data2: -1)
      event?.cgEvent?.post(tap: .cghidEventTap)
    }
  }

  // Ordinary keys go in at the session level: a burst posted at the HID
  // level loses events, so a suggestion would erase only part of the word.
  private static let source = CGEventSource(stateID: .combinedSessionState)

  static let functionKeyCodes = [
    kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
    kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
  ].map { CGKeyCode($0) }

  /// F1 to F12, flagged as a real function key press.
  static func function(_ number: Int) {
    tap(functionKeyCodes[number - 1], flags: .maskSecondaryFn)
  }

  /// Cmd-Shift-3 (the whole screen), 4 (an area you drag out) or 5 (the
  /// screenshot toolbar), the system's own shortcuts, so the shot lands
  /// wherever the keyboard's would, with its thumbnail. Posted at the HID
  /// level: system shortcuts never see a session-level press.
  static func screenshot(_ number: Int) {
    let code = [3: kVK_ANSI_3, 4: kVK_ANSI_4, 5: kVK_ANSI_5][number]!
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
      event?.flags = [.maskCommand, .maskShift]
      event?.post(tap: .cghidEventTap)
    }
  }

  static func backspace(_ times: Int) {
    for _ in 0..<times { tap(CGKeyCode(kVK_Delete), flags: []) }
  }

  /// Types text into the focused field regardless of keyboard layout.
  static func type(_ text: String) {
    // One character per event: apps read only part of a multi-character
    // event, TextEdit for one drops a trailing space.
    for character in text {
      var chunk = Array(character.utf16)
      for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
        event?.flags = []
        event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
        event?.post(tap: .cgAnnotatedSessionEventTap)
      }
    }
  }

  /// Keys by the names a shortcut such as "cmd+shift+t" uses, as on a US
  /// keyboard.
  private static let named: [String: Int] = [
    "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
    "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
    "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
    "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
    "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
    "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
    "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
    "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal,
    ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period,
    "/": kVK_ANSI_Slash, "\\": kVK_ANSI_Backslash, "`": kVK_ANSI_Grave,
    "tab": kVK_Tab, "space": kVK_Space, "return": kVK_Return, "delete": kVK_Delete, "escape": kVK_Escape,
    "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
  ]
  private static let modifiers: [String: CGEventFlags] = [
    "cmd": .maskCommand, "command": .maskCommand, "shift": .maskShift,
    "opt": .maskAlternate, "option": .maskAlternate, "alt": .maskAlternate,
    "ctrl": .maskControl, "control": .maskControl,
  ]

  /// The key and modifiers of a shortcut such as "cmd+shift+t", or nil if
  /// it names a key there is no code for.
  static func parse(_ shortcut: String) -> (code: CGKeyCode, flags: CGEventFlags)? {
    var parts = shortcut.lowercased().split(separator: "+").map(String.init)
    guard let key = parts.popLast() else { return nil }
    var flags: CGEventFlags = []
    for part in parts {
      guard let flag = modifiers[part] else { return nil }
      flags.insert(flag)
    }
    if let number = Int(key.dropFirst()), key.hasPrefix("f"), (1...12).contains(number) {
      return (functionKeyCodes[number - 1], flags.union(.maskSecondaryFn))
    }
    guard let code = named[key] else { return nil }
    // The arrows are keypad keys, flagged as the keyboard flags them.
    if ["left", "right", "up", "down"].contains(key) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
    return (CGKeyCode(code), flags)
  }

  /// Presses a shortcut such as "cmd+t" in the app in front.
  static func shortcut(_ shortcut: String) {
    guard let (code, flags) = parse(shortcut) else { return }
    tap(code, flags: flags)
  }

  private static func tap(_ code: CGKeyCode, flags: CGEventFlags) {
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
      // Set explicitly so a modifier the user happens to hold is not added.
      event?.flags = flags
      event?.post(tap: .cgAnnotatedSessionEventTap)
    }
  }

  /// Runs a shortcut from the Shortcuts app without waiting for it. If it
  /// is missing or fails, `failed` gets the reason.
  static func runShortcut(_ name: String, failed: @escaping @MainActor (String) -> Void) {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/shortcuts")
    process.arguments = ["run", name]
    let errors = Pipe()
    process.standardError = errors
    process.terminationHandler = { process in
      guard process.terminationStatus != 0 else { return }
      let reason = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      Task { @MainActor in failed(reason) }
    }
    do { try process.run() } catch { failed(error.localizedDescription) }
  }
}
