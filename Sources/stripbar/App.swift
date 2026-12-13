import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var layout = Layout()
  private var bar: StripBar!
  private let focus = FocusReader()
  private let suggester = Suggester()
  private let nowPlaying = NowPlayingWatcher()
  private let playback = PlaybackWatcher()
  private let agents = AgentWatcher()
  private let apps = AppsWatcher()
  private let typed = TypedText()
  private let mute = MuteWatcher()
  private let dnd = DNDWatcher()
  private let appControls = AppControlsWatcher()
  private let calls = CallWatcher()
  private var suggestions: Suggestions?
  /// The dialog the front app is showing, whose buttons the bar shows.
  private var dialog: Dialog?
  /// The text before the caret that suggestions were last asked for.
  private var askedFor: String?
  /// When the Do Not Disturb button last ran a shortcut.
  private var dndPressedAt = Date.distantPast
  /// Taps on the screenshot button so far, and the press they will make:
  /// one tap Cmd-Shift-4, two Cmd-Shift-3, three Cmd-Shift-5.
  private var screenshotTaps = 0
  private var screenshotPress: DispatchWorkItem?
  /// Another app came forward, or the Mac woke, and may have covered the bar.
  private var reassertPending = false
  private var appControlsCheck: Timer?
  /// The app whose own call bar was put away with stripbar's Control Strip
  /// button; stripbar stays until the call ends or another app comes forward.
  private var ownBarDeclined: pid_t?

  func applicationDidFinishLaunching(_ notification: Notification) {
    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    loadLayout()

    nowPlaying.pollAndWait()
    bar = StripBar(layout: layout, track: nowPlaying.track)
    bar.dndOn = UserDefaults.standard.bool(forKey: "dndOn")
    bar.swipesSpaces = UserDefaults.standard.bool(forKey: "swipesSpaces")
    bar.space = Spaces.current()
    // Swiping left shows the Space to the right, as a trackpad swipe does.
    bar.onSpaceSwipe = { Spaces.step(right: $0) }
    bar.onSpaceTap = {
      Log.write("spaces: tap \($0)")
      Spaces.go(to: $0)
    }
    bar.onClockDoubleTap = { [unowned self] in
      Spaces.missionControl()
      self.showControls()
    }
    bar.onSwipesSpacesChange = { UserDefaults.standard.set($0, forKey: "swipesSpaces") }
    bar.onItem = { [unowned self] in self.press($0) }
    bar.onCandidate = { [unowned self] in self.pick($0) }
    suggester.onSuggestions = { [unowned self] in
      self.suggestions = $0
      self.bar.setSuggestions($0)
    }
    bar.onDialogButton = { [unowned self] in self.pressDialogButton($0) }
    // What a tap brings forward must wait for Mission Control to close.
    bar.onAgent = { [unowned self] agent in Spaces.leaveMissionControl { self.agents.focus(agent) } }
    bar.onTrack = { [unowned self] in Spaces.leaveMissionControl { self.nowPlaying.show() } }
    nowPlaying.onChange = { [unowned self] in
      self.bar.setTrack(self.nowPlaying.track, art: self.nowPlaying.art)
      self.fitBar()
      self.showPlaying()
    }
    playback.onChange = { [unowned self] in self.showPlaying() }
    playback.start()
    agents.onChange = { [unowned self] in
      self.bar.setAgents(self.agents.agents)
      self.fitBar()
    }
    bar.onApp = { [unowned self] app in Spaces.leaveMissionControl { self.apps.open(app) } }
    bar.onAppsMove = { [unowned self] in self.apps.arrange($0) }
    apps.onChange = { [unowned self] in self.bar.setApps(self.apps.apps, front: self.apps.front) }
    apps.start()
    // The front app's buttons are read only while their page shows, since
    // reading an app's menus can take a moment.
    bar.onAppControlsShown = { [unowned self] in self.showAppControls() }
    bar.onAppAction = { [unowned self] index in
      guard index < self.appControls.actions.count else { return }
      self.appControls.perform(self.appControls.actions[index])
      // A tap may turn other items on or off.
      self.showAppControlsSoon()
    }
    bar.onCallButton = { [unowned self] in self.calls.press($0) }
    calls.onChange = { [unowned self] in
      self.bar.setCall(self.calls.call)
      // An app's call items (FaceTime's Use Portrait) turn on with a call.
      self.showAppControlsSoon()
      if self.calls.call == nil { self.ownBarDeclined = nil }
      // The app's own call bar shows, or goes, as soon as the call does.
      self.tick()
    }
    bar.onTrayTap = { [unowned self] in
      guard let front = NSWorkspace.shared.frontmostApplication, self.showsOwnBar(front) else { return }
      self.ownBarDeclined = front.processIdentifier
      // While the app's own bar showed, its buttons were not read.
      self.showAppControls()
    }
    if bar.showsAppControls { showAppControls() }
    listenForTests()
    // The mute and Do Not Disturb buttons light up while each is on.
    bar.muted = mute.muted
    mute.onChange = { [unowned self] in self.bar.muted = self.mute.muted }

    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      let pid = app?.processIdentifier
      MainActor.assumeIsolated {
        if self.calls.call != nil {
          Log.write("front:\(app?.bundleIdentifier ?? "?")[\(pid ?? 0)] ownBar=\(app.map(self.showsOwnBar) ?? false)")
        }
        if let pid { self.focus.enableAccessibility(of: pid) }
        // Also while an app's own call bar covers the page, so the next
        // app's buttons are ready when stripbar comes back.
        if self.bar.onAppControlsPage { self.showAppControls(for: app) }
        if pid != self.ownBarDeclined { self.ownBarDeclined = nil }
        self.reassertPending = true
        self.tickSoon()
      }
    }
    center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated {
        self.bar.space = Spaces.current()
        Log.write(
          "spaces: changed to \(self.bar.space.map { "\($0.index)/\($0.count)" } ?? "?") front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")"
        )
      }
    }
    for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
      center.addObserver(forName: name, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { self.reassertPending = true }
      }
    }

    // The focus, the text before the caret and dialogs change on a key or a
    // click, so the bar is checked just after each; the timer only catches
    // what changes by itself.
    // Which of the app's items can be used changes the same way, so they
    // are checked again then too, not on a timer.
    NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseUp, .rightMouseUp]) { _ in
      MainActor.assumeIsolated {
        self.tickSoon()
        self.showAppControlsSoon()
      }
    }
    let timer = Timer(timeInterval: 1, repeats: true) { _ in
      MainActor.assumeIsolated {
        self.tick()
        // An app found with no buttons may have had no menus yet.
        if self.bar.showsAppControls, self.appControls.hasNone { self.showAppControls() }
      }
    }
    RunLoop.main.add(timer, forMode: .common)

    let watch = Timer(timeInterval: 2, repeats: true) { _ in
      MainActor.assumeIsolated {
        self.nowPlaying.poll()
        self.agents.poll()
        self.dnd.poll()
        self.syncDND()
        self.calls.poll()
        // Spaces added or removed in Mission Control send no notification.
        self.bar.space = Spaces.current()
      }
    }
    RunLoop.main.add(watch, forMode: .common)
    watch.fire()
  }

  /// The Do Not Disturb button shows whether a Focus is really on. After a
  /// tap it shows the state asked for while the shortcut runs; if the
  /// shortcut fails or does not change the Focus, it goes back.
  private func syncDND() {
    guard let on = dnd.on, on != bar.dndOn, Date().timeIntervalSince(dndPressedAt) > 5 else { return }
    bar.dndOn = on
    UserDefaults.standard.set(on, forKey: "dndOn")
  }

  /// The play/pause button shows the system's playback state, or, while
  /// Spotifast's track shows, Spotifast's own. When the system's player is
  /// another app (a browser tab, Music), that one also gets a play/pause
  /// button of its own with its icon, track or not.
  private func showPlaying() {
    let spotifast = NowPlayingWatcher.bundleID
    if let track = nowPlaying.track {
      // The helper hears of a change sooner than Spotifast is asked again.
      bar.playing = playback.app == spotifast ? playback.playing ?? track.playing : track.playing
    } else {
      bar.playing = playback.playing
    }
    guard let app = playback.app, app != spotifast, let playing = playback.playing else {
      bar.otherPlayer = nil
      return
    }
    let icon = NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.icon
      ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).map { NSWorkspace.shared.icon(forFile: $0.path) }
    bar.otherPlayer = (icon, playing)
  }

  private func showAppControls(for activated: NSRunningApplication? = nil) {
    guard appControls.update(for: activated) else { return }
    bar.setAppControls(app: appControls.app, actions: appControls.actions)
    writeTestLog("buttons \(appControls.app?.localizedName ?? "-"): \(appControls.actions.map(\.title))")
  }

  /// Checks the app's items again once a key or click has had its effect,
  /// once for a burst of them.
  private func showAppControlsSoon() {
    guard bar.showsAppControls else { return }
    appControlsCheck?.invalidate()
    let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
      MainActor.assumeIsolated { if self.bar.showsAppControls { self.showAppControls() } }
    }
    RunLoop.main.add(timer, forMode: .common)
    appControlsCheck = timer
  }

  /// Shrinks everything a little when a track shows and would cut the
  /// first page's clock, or shares a page with the agents.
  private func fitBar() {
    let together = layout.rows.contains { $0.contains("agents") && $0.contains("nowPlaying") }
    bar.compact = nowPlaying.track != nil && (bar.trackCrowdsClock || together && !agents.agents.isEmpty)
  }

  func applicationWillTerminate(_ notification: Notification) {
    bar.remove()
  }

  private var soon: [Timer] = []

  /// Checks once the front app has handled a key or click, and again for
  /// slower ones (Chromium), each burst of input starting the wait over.
  private func tickSoon() {
    for timer in soon { timer.invalidate() }
    soon = [0.05, 0.3].map { delay in
      let timer = Timer(timeInterval: delay, repeats: false) { _ in
        MainActor.assumeIsolated { self.tick() }
      }
      RunLoop.main.add(timer, forMode: .common)
      return timer
    }
  }

  private func tick() {
    let front = NSWorkspace.shared.frontmostApplication
    // FaceTime's own call buttons, rather than stripbar's. Decided before
    // putting stripbar's bar up again, which would cover them for a moment.
    if let front, showsOwnBar(front) {
      reassertPending = false
      askedFor = nil
      return bar.show(.native)
    }
    if reassertPending {
      reassertPending = false
      bar.reassert()
    }
    guard let front else { return showControls() }
    // Our own alert is open; keep whatever is showing.
    if front.processIdentifier == getpid() { return }
    guard AXIsProcessTrusted() else { return showControls() }
    // A question the app is asking comes before anything else.
    dialog = focus.dialog(in: front.processIdentifier)
    if let dialog {
      askedFor = nil
      return bar.showDialog(dialog)
    }
    switch focusState(in: front) {
    case .other:
      showControls()
    // Mission Control takes the keys; the field behind it gets none.
    case .text where Spaces.missionControlShowing():
      showControls()
    // The suggestions show only once the spelling button opens them.
    case .text where !bar.suggestionsOpen:
      showControls(inTextField: true)
    case .text(prefix: nil):
      askedFor = nil
      bar.inTextField = true
      bar.show(.native)
    case .text(prefix: let prefix?):
      bar.inTextField = true
      bar.show(.typing)
      guard prefix != askedFor else { return }
      askedFor = prefix
      suggester.request(for: prefix, limit: layout.suggestionCount)
    }
  }

  /// In a terminal, the text typed since the cursor last moved; anywhere
  /// else, the focused field as accessibility reports it.
  private func focusState(in app: NSRunningApplication) -> FocusState {
    guard layout.terminalApps.contains(app.bundleIdentifier ?? "") else {
      return focus.read(in: app.processIdentifier)
    }
    return typed.text.isEmpty ? .other : .text(prefix: typed.text)
  }

  /// Whether the front app is on a call and its own Touch Bar, with its
  /// call buttons, should show instead of stripbar's.
  private func showsOwnBar(_ front: NSRunningApplication) -> Bool {
    guard let call = calls.call, call.app.processIdentifier == front.processIdentifier,
      layout.ownBarDuringCalls.contains(front.bundleIdentifier ?? "")
    else { return false }
    return ownBarDeclined != front.processIdentifier
  }

  private func showControls(inTextField: Bool = false) {
    askedFor = nil
    bar.inTextField = inTextField
    bar.show(.controls)
  }

  private func press(_ item: Item) {
    switch item {
    // Beside Spotifast's track the playback buttons control Spotifast, even
    // while the media keys would reach a browser tab.
    case .media(let name) where nowPlaying.track != nil && NowPlayingWatcher.commands[name] != nil:
      nowPlaying.send(NowPlayingWatcher.commands[name]!)
    case .media(let name): Keys.media(Item.mediaKeys[name]!.key)
    // Shown only while the media keys reach that other player.
    case .otherPlayPause: Keys.media(Item.mediaKeys["playPause"]!.key)
    case .function(let number): Keys.function(number)
    case .screenshot:
      // Taps close together count up; the shortcut goes once they stop.
      screenshotTaps += 1
      screenshotPress?.cancel()
      let press = DispatchWorkItem { [unowned self] in
        Keys.screenshot([1: 4, 2: 3][self.screenshotTaps] ?? 5)
        self.screenshotTaps = 0
      }
      screenshotPress = press
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: press)
    case .dnd:
      dndPressedAt = Date()
      bar.dndOn.toggle()
      UserDefaults.standard.set(bar.dndOn, forKey: "dndOn")
      let shortcut = bar.dndOn ? layout.dndOnShortcut : layout.dndOffShortcut
      Keys.runShortcut(shortcut) { [unowned self] reason in
        self.alert("The Do Not Disturb button ran the shortcut \"\(shortcut)\", and it failed:\n\n\(reason)")
      }
    case .project:
      let folder = layout.projectFolder
      Spaces.leaveMissionControl { self.agents.newTab(in: folder) }
    case .claudeProjects:
      let folder = layout.claudeProjectsFolder
      Spaces.leaveMissionControl { self.agents.newTab(in: folder) }
    case .projects:
      let folder = layout.projectsFolder
      Spaces.leaveMissionControl { self.agents.newTab(in: folder) }
    case .spelling:
      bar.suggestionsOpen.toggle()
      tick()
    case .suggestions, .agents, .apps, .appControls, .nowPlaying, .spaces, .gap, .flex: break
    }
  }

  private func pick(_ index: Int) {
    guard let suggestions, index < suggestions.candidates.count,
      let front = NSWorkspace.shared.frontmostApplication,
      focusState(in: front) == .text(prefix: suggestions.prefix)
    else { return }
    let candidate = suggestions.candidates[index]
    Keys.backspace(candidate.erase)
    Keys.type(candidate.insert)
    typed.replace(erase: candidate.erase, insert: candidate.insert)
    // stripbar's own keys reach no global monitor.
    tickSoon()
  }

  private func pressDialogButton(_ index: Int) {
    guard let dialog, index < dialog.elements.count else { return }
    AXUIElementPerformAction(dialog.elements[index], kAXPressAction as CFString)
    tickSoon()
  }

  private func loadLayout() {
    do {
      layout = try Layout.load()
      let unknown = layout.unknownItems
      if !unknown.isEmpty {
        alert("Unknown items in layout.json, skipped: \(unknown.joined(separator: ", "))")
      }
    } catch {
      alert("layout.json could not be read, so the default layout is in use.\n\n\(error)")
    }
    typed.apps = Set(layout.terminalApps)
    appControls.custom = layout.appControls
    let badKeys = layout.appControls.values.joined().compactMap(\.key).filter { Keys.parse($0) == nil }
    if !badKeys.isEmpty {
      alert("Unknown shortcuts in appControls in layout.json: \(badKeys.joined(separator: ", "))")
    }
  }

  /// Where test-facetime.sh reads what the bar did while it ran.
  static let testLog = URL.libraryDirectory.appending(path: "Logs/stripbar-test/switches.log")
  private var testLog: FileHandle?

  /// Commands from test-facetime.sh, sent as a distributed notification:
  /// `start` and `stop` logging every switch of the bar, `mark:<text>` in
  /// the log, `page:apps` or `page:first`, `call:on` or `call:off` for a
  /// pretend call in FaceTime. Also `space:<n>` as a tap on Space n
  /// (from 0), and `keys:left` or `keys:right` as a swipe on the bar.
  private func listenForTests() {
    bar.onSwitch = { [unowned self] what in self.writeTestLog(what) }
    DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name("local.stripbar.test"), object: nil, queue: .main
    ) { note in
      let command = note.object as? String ?? ""
      MainActor.assumeIsolated { self.runTest(command) }
    }
  }

  private func runTest(_ command: String) {
    switch command {
    case "start":
      try? FileManager.default.createDirectory(
        at: Self.testLog.deletingLastPathComponent(), withIntermediateDirectories: true)
      FileManager.default.createFile(atPath: Self.testLog.path, contents: nil)
      testLog = try? FileHandle(forWritingTo: Self.testLog)
    case "stop":
      try? testLog?.close()
      testLog = nil
    case "page:apps": bar.turnToAppControlsPage()
    case "page:first": bar.turnToFirstPage()
    case "page:next": bar.turnPage(left: true)
    // Lights the button only, without running the Focus shortcuts.
    case "dnd:lit", "dnd:unlit":
      // Held for 5 s, as after a tap, before the real Focus shows again.
      dndPressedAt = Date()
      bar.dndOn = command == "dnd:lit"
    case "dnd:restore": bar.dndOn = UserDefaults.standard.bool(forKey: "dndOn")
    case "call:on", "call:off":
      calls.fakeApp =
        command == "call:on"
        ? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.FaceTime").first : nil
      calls.poll()
    case "keys:left", "keys:right": Spaces.step(right: command == "keys:right")
    case _ where command.hasPrefix("space:"):
      // As a tap on that Space's number, counted from 0.
      guard let index = Int(command.dropFirst("space:".count)) else { return }
      Spaces.go(to: index)
    default:
      guard command.hasPrefix("mark:") else { return }
      writeTestLog(command)
      return
    }
    writeTestLog("did \(command)")
  }

  private func writeTestLog(_ line: String) {
    guard let testLog else { return }
    let time = String(format: "%.3f", Date().timeIntervalSince1970)
    testLog.write(Data("\(time) \(line)\n".utf8))
  }

  private func alert(_ text: String) {
    let alert = NSAlert()
    alert.messageText = "stripbar"
    alert.informativeText = text
    NSApp.activate()
    alert.runModal()
  }
}
