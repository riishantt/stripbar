import AppKit
import CoreAudio

/// A call going on in some app, and its buttons as accessibility shows them.
struct Call {
  let app: NSRunningApplication
  /// The buttons, when found. In a browser tab they are looked for only
  /// on a tap: a web page is too big to read every few seconds.
  let end: AXUIElement?
  let mute: AXUIElement?
  let camera: AXUIElement?
  /// Read from the buttons' labels ("Unmute", "Turn on camera"); nil when unknown.
  let muted: Bool?
  let cameraOff: Bool?
  let inBrowser: Bool
  var since = Date()

  /// Differs in what the bar shows.
  func looksLike(_ other: Call?) -> Bool {
    app.processIdentifier == other?.app.processIdentifier && muted == other?.muted
      && cameraOff == other?.cameraOff && (mute == nil) == (other?.mute == nil)
      && (camera == nil) == (other?.camera == nil)
  }
}

enum CallButton { case end, mute, camera }

/// Finds a call in a calling app (FaceTime, WhatsApp, Zoom, Teams…) or a
/// Google Meet tab, and presses its buttons. Looked for only while some
/// app is using the microphone, then followed until it ends.
@MainActor
final class CallWatcher {
  var onChange: (() -> Void)?
  private(set) var call: Call?
  private var enabled: Set<pid_t> = []
  /// A pretend call in this app, so test-facetime.sh can check the bar
  /// during a call without calling anyone.
  var fakeApp: NSRunningApplication?

  static let apps: Set<String> = [
    "com.apple.FaceTime", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.facebook.archon",
    "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap",
    "com.hnc.Discord", "Cisco-Systems.Spark", "com.skype.skype",
  ]

  func poll() {
    let start = Date()
    scanNotes = []
    sawCallView = false
    readWindows = false
    let recording = Self.recordingProcesses()
    var next: Call?
    var kept = ""
    if let fakeApp {
      next = Call(app: fakeApp, end: nil, mute: nil, camera: nil, muted: nil, cameraOff: nil, inBrowser: false)
    } else if let call, !call.inBrowser {
      // The call's app is looked at first: a call goes on in the same app.
      next = call.app.isTerminated ? nil : scan(call.app)
      if next != nil { misses = 0 }
      if next == nil, !call.app.isTerminated {
        // Its buttons are not proof it ended. FaceTime takes its End,
        // Mute and Camera buttons out of the window a few seconds after
        // the pointer stops moving, and a read of the window can fail
        // while the app is busy. The call goes on while its audio still
        // records or its window still shows the call; only when neither
        // has for two checks in a row has it ended.
        let audio = Self.callAudio(of: call.app, in: recording)
        if audio || sawCallView {
          misses = 0
          kept = "kept (audio=\(audio) view=\(sawCallView))"
        } else if readWindows {
          // The window was read and shows no call, and nothing records:
          // hung up.
          misses = 2
          kept = "ended"
        } else {
          misses += 1
          kept = "kept, unreadable window, miss \(misses) of 2"
        }
        if misses < 2 { next = call }
      }
      if next == nil { next = find() }
    } else {
      next = call != nil || !recording.isEmpty ? find() : nil
    }
    if next == nil { misses = 0 }
    if let found = next, let call, found.app.processIdentifier == call.app.processIdentifier {
      next?.since = call.since
    }
    let changed = next.map { !$0.looksLike(call) } ?? (call != nil)
    // Every poll during a call, and whenever the microphone starts or stops.
    let microphone = !recording.isEmpty
    let micChanged = microphone != lastMicrophone
    lastMicrophone = microphone
    if changed || call != nil || next != nil || micChanged {
      let ms = Int(Date().timeIntervalSince(start) * 1000)
      let recorders = recording.map { "\($0.bundle ?? "?")[\($0.pid)]" }.joined(separator: ",")
      Log.write(
        "calls: \(call.map(Self.describe) ?? "none") -> \(next.map(Self.describe) ?? "none") \(kept)"
          + " recording=[\(recorders)] \(ms)ms \(scanNotes.joined(separator: "; "))")
    }
    call = next
    if changed { onChange?() }
  }

  /// What the last scan saw in each app's windows, for the log.
  private var scanNotes: [String] = []
  private var lastMicrophone: Bool?
  /// Checks in a row that found no sign of the call going on.
  private var misses = 0
  /// The last scan saw the call's own view (FaceTime's "Your video") even
  /// with the buttons hidden.
  private var sawCallView = false
  /// The last scan read the app's windows and found at least one.
  private var readWindows = false

  /// Apple's calls (FaceTime, and phone calls through FaceTime) record
  /// through avconferenced rather than the app itself.
  private static let appleCallApps: Set<String> = ["com.apple.FaceTime", "com.apple.mobilephone"]

  /// Whether the call's audio still records: in the app itself, in
  /// avconferenced for FaceTime, and for other apps in one of their own
  /// helpers (Electron's "com.hnc.Discord.helper", or a child process).
  /// Another app recording does not count: Spotifast keeps the microphone
  /// open for hours, and that once kept an unanswered WhatsApp call on
  /// the bar long after it stopped ringing.
  private static func callAudio(of app: NSRunningApplication, in recording: [(pid: pid_t, bundle: String?)]) -> Bool {
    let pid = app.processIdentifier
    if recording.contains(where: { $0.pid == pid }) { return true }
    let bundle = app.bundleIdentifier ?? ""
    if appleCallApps.contains(bundle) {
      return recording.contains { $0.bundle == "com.apple.avconferenced" }
    }
    return recording.contains { process in
      (!bundle.isEmpty && process.bundle?.hasPrefix(bundle + ".") == true) || parent(of: process.pid) == pid
    }
  }

  private static func parent(of pid: pid_t) -> pid_t? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return pid_t(info.pbi_ppid)
  }

  private static func describe(_ call: Call) -> String {
    "\(call.app.bundleIdentifier ?? "?")[\(call.app.processIdentifier)]"
      + " end=\(call.end != nil) mute=\(call.muted.map(String.init) ?? "-") camOff=\(call.cameraOff.map(String.init) ?? "-")"
  }

  func press(_ button: CallButton) {
    guard let call else { return }
    let element =
      switch button {
      case .end: call.end
      case .mute: call.mute
      case .camera: call.camera
      }
    guard let element = element ?? (call.inBrowser ? searchTab(of: call.app, for: button) : nil) else { return }
    AXUIElementPerformAction(element, kAXPressAction as CFString)
    // The labels change with the press: read them again once they have.
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.poll() }
    }
  }

  private func find() -> Call? {
    let running = NSWorkspace.shared.runningApplications
    for app in running where Self.apps.contains(app.bundleIdentifier ?? "") {
      if let call = scan(app) { return call }
    }
    // A Meet tab's title starts "Meet". While the call goes on its page
    // keeps the title, so it counts until the tab shows something else.
    for app in running where AppAction.browsers.contains(app.bundleIdentifier ?? "") {
      if meetWindow(of: app) != nil {
        return Call(app: app, end: nil, mute: nil, camera: nil, muted: nil, cameraOff: nil, inBrowser: true)
      }
    }
    return nil
  }

  /// The call's buttons in the app's windows, if it has an end button.
  private func scan(_ app: NSRunningApplication) -> Call? {
    var end: AXUIElement?
    var mute: (element: AXUIElement, label: String)?
    var camera: (element: AXUIElement, label: String)?
    let errors = scanNotes.count
    let found = windows(of: app)
    readWindows = !found.isEmpty && scanNotes.count == errors
    var labels: [String] = []
    for window in found {
      AX.walk(window, budget: 1500) { element, label, identifier in
        if labels.count < 12 { labels.append(label) }
        if identifier == "LocalParticipantView" { sawCallView = true }
        if end == nil, Self.isEnd(label) { end = element }
        if mute == nil, Self.isMute(label) { mute = (element, label) }
        if camera == nil, Self.isCamera(label) { camera = (element, label) }
        return end != nil && mute != nil && camera != nil
      }
      if end != nil { break }
    }
    if end == nil || app.bundleIdentifier == "com.apple.FaceTime" {
      scanNotes.append(
        "\(app.bundleIdentifier ?? "?"): \(found.count) windows, end=\(end != nil), buttons=\(labels)")
    }
    guard let end else { return nil }
    return Call(
      app: app, end: end, mute: mute?.element, camera: camera?.element,
      muted: mute.map { Self.saysOff($0.label, verb: "unmute") },
      cameraOff: camera.map { Self.saysOff($0.label, verb: "start") }, inBrowser: false)
  }

  /// A button in the Meet tab, walked for when tapped.
  private func searchTab(of app: NSRunningApplication, for button: CallButton) -> AXUIElement? {
    guard let window = meetWindow(of: app) else { return nil }
    var found: AXUIElement?
    AX.walk(window, budget: 8000) { element, label, _ in
      let matches =
        switch button {
        case .end: Self.isEnd(label)
        case .mute: Self.isMute(label)
        case .camera: Self.isCamera(label)
        }
      if matches { found = element }
      return matches
    }
    return found
  }

  private func meetWindow(of app: NSRunningApplication) -> AXUIElement? {
    windows(of: app).first { AX.string($0, kAXTitleAttribute)?.hasPrefix("Meet") == true }
  }

  private func windows(of app: NSRunningApplication) -> [AXUIElement] {
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    // A hung app must not stall the Touch Bar.
    AXUIElementSetMessagingTimeout(ax, 0.1)
    // Electron and Chromium build their accessibility tree only when asked.
    if enabled.insert(app.processIdentifier).inserted {
      AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value)
    if result != .success { scanNotes.append("\(app.bundleIdentifier ?? "?") windows error \(result.rawValue)") }
    return value as? [AXUIElement] ?? []
  }

  private static func isEnd(_ label: String) -> Bool {
    ["end", "end call", "leave", "leave call", "hang up", "end meeting", "leave meeting", "leave huddle", "disconnect"]
      .contains(label) || ["end call", "leave call", "hang up"].contains { label.hasPrefix($0) }
  }

  private static func isMute(_ label: String) -> Bool {
    label.contains("mute") || label.contains("microphone")
  }

  private static func isCamera(_ label: String) -> Bool {
    label.contains("camera") || label.contains("video")
  }

  /// Whether a toggle's label asks to turn its thing back on, so it is off
  /// now: "Unmute", "Start Video", "Turn on camera", "Turn camera on".
  private static func saysOff(_ label: String, verb: String) -> Bool {
    label.hasPrefix(verb) || label.hasPrefix("turn on") || (label.hasPrefix("turn ") && label.hasSuffix(" on"))
  }

  /// The processes recording from any microphone, by pid and bundle ID.
  private static func recordingProcesses() -> [(pid: pid_t, bundle: String?)] {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
    var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
    return processes.compactMap { process in
      address.mSelector = kAudioProcessPropertyIsRunningInput
      var running: UInt32 = 0
      var size = UInt32(MemoryLayout<UInt32>.size)
      guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr, running != 0 else {
        return nil
      }
      address.mSelector = kAudioProcessPropertyPID
      var pid: pid_t = 0
      size = UInt32(MemoryLayout<pid_t>.size)
      AudioObjectGetPropertyData(process, &address, 0, nil, &size, &pid)
      address.mSelector = kAudioProcessPropertyBundleID
      var bundle: Unmanaged<CFString>?
      size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      let found = AudioObjectGetPropertyData(process, &address, 0, nil, &size, &bundle) == noErr
      return (pid, found ? bundle?.takeRetainedValue() as String? : nil)
    }
  }
}
