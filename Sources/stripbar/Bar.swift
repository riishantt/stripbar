import AppKit
import IOKit.hidsystem
import TouchBarPrivate

extension NSColor {
  /// The bezel of a button that is on (mute, Do Not Disturb, an open list):
  /// the light grey of the Space showing among the Space numbers.
  static let selectedBezel = NSColor(white: 1, alpha: 0.5)
  /// The symbol on such a button: white, as on the Space showing.
  static let selectedSymbol = NSColor.white
}

extension NSButton {
  /// Lights the button grey while on, with a softer grey symbol. The Touch
  /// Bar ignores `contentTintColor` (and would turn a template symbol black
  /// on a lit bezel), so the symbol is drawn in the colour itself; off, it
  /// is drawn white, as a template symbol shows there.
  func light(_ on: Bool) {
    bezelColor = on ? .selectedBezel : nil
    if let symbol = image {
      image = symbol.withSymbolConfiguration(.init(paletteColors: [on ? .selectedSymbol : .white]))
    }
  }
}

/// A name you can put in `controls` or `typing` in layout.json.
enum Item: Hashable {
  case media(String)
  case dnd
  case function(Int)
  case suggestions
  /// Opens and closes the suggestions; shown only while a text field has focus.
  case spelling
  case agents
  /// The apps open in the Dock; tap one to bring it forward.
  case apps
  /// Buttons for the app in front, and a call's controls while one is on.
  case appControls
  /// Opens a Ghostty tab in `projectFolder`.
  case project
  /// Opens a Ghostty tab in `claudeProjectsFolder`.
  case claudeProjects
  /// Opens a Ghostty tab in `projectsFolder`.
  case projects
  case nowPlaying
  /// Play/pause for whatever else is playing (a browser tab, Music) while
  /// Spotifast's track shows, with that app's icon; hidden when nothing is.
  case otherPlayPause
  /// Cmd-Shift-4: the crosshair for taking a screenshot of an area you drag
  /// out; double-tapped Cmd-Shift-3, the whole screen; triple-tapped
  /// Cmd-Shift-5, the screenshot toolbar.
  case screenshot
  /// A number for each Space, the one showing lit; tap one to go there.
  /// Hidden while swipes switch Space, when the clock shows the numbers.
  case spaces
  case gap
  case flex

  /// Media keys by layout name: the NX_KEYTYPE_* code and the SF Symbol.
  static let mediaKeys: [String: (key: Int32, symbol: String)] = [
    "previous": (NX_KEYTYPE_PREVIOUS, "backward.fill"),
    "playPause": (NX_KEYTYPE_PLAY, "playpause.fill"),
    "next": (NX_KEYTYPE_NEXT, "forward.fill"),
    "mute": (NX_KEYTYPE_MUTE, "speaker.slash.fill"),
    "volumeDown": (NX_KEYTYPE_SOUND_DOWN, "speaker.wave.1.fill"),
    "volumeUp": (NX_KEYTYPE_SOUND_UP, "speaker.wave.3.fill"),
    "brightnessDown": (NX_KEYTYPE_BRIGHTNESS_DOWN, "sun.min.fill"),
    "brightnessUp": (NX_KEYTYPE_BRIGHTNESS_UP, "sun.max.fill"),
    "keyboardLightDown": (NX_KEYTYPE_ILLUMINATION_DOWN, "light.min"),
    "keyboardLightUp": (NX_KEYTYPE_ILLUMINATION_UP, "light.max"),
  ]
  /// Media keys that keep stepping while held.
  static let repeatingKeys: Set<String> = [
    "volumeDown", "volumeUp", "brightnessDown", "brightnessUp", "keyboardLightDown", "keyboardLightUp",
  ]

  init?(name: String) {
    switch name {
    case "dnd": self = .dnd
    case "suggestions": self = .suggestions
    case "spelling": self = .spelling
    case "agents": self = .agents
    case "apps": self = .apps
    case "appControls": self = .appControls
    case "project": self = .project
    case "claudeProjects": self = .claudeProjects
    case "projects": self = .projects
    case "nowPlaying": self = .nowPlaying
    case "otherPlayPause": self = .otherPlayPause
    case "screenshot": self = .screenshot
    case "spaces": self = .spaces
    case "gap": self = .gap
    case "flex": self = .flex
    case _ where Self.mediaKeys[name] != nil: self = .media(name)
    case _ where name.hasPrefix("f"):
      guard let number = Int(name.dropFirst()), (1...12).contains(number) else { return nil }
      self = .function(number)
    default: return nil
    }
  }

  func identifier(compact: Bool) -> NSTouchBarItem.Identifier {
    switch self {
    case .media(let name): NSTouchBarItem.Identifier("stripbar.\(name)")
    case .dnd: NSTouchBarItem.Identifier("stripbar.dnd")
    case .function(let number): NSTouchBarItem.Identifier("stripbar.f\(number)")
    case .suggestions: NSTouchBarItem.Identifier("stripbar.suggestions")
    case .spelling: NSTouchBarItem.Identifier("stripbar.spelling")
    case .agents: NSTouchBarItem.Identifier("stripbar.agents")
    case .apps: NSTouchBarItem.Identifier("stripbar.apps")
    case .appControls: NSTouchBarItem.Identifier("stripbar.appControls")
    case .project: NSTouchBarItem.Identifier("stripbar.project")
    case .claudeProjects: NSTouchBarItem.Identifier("stripbar.claudeProjects")
    case .projects: NSTouchBarItem.Identifier("stripbar.projects")
    case .nowPlaying: NSTouchBarItem.Identifier("stripbar.nowPlaying")
    case .otherPlayPause: NSTouchBarItem.Identifier("stripbar.otherPlayPause")
    case .screenshot: NSTouchBarItem.Identifier("stripbar.screenshot")
    case .spaces: NSTouchBarItem.Identifier("stripbar.spaces")
    case .gap: compact ? .fixedSpaceSmall : .fixedSpaceLarge
    case .flex: NSTouchBarItem.Identifier("stripbar.flex")
    }
  }
}

/// The system-wide Touch Bar, shown above every app, switching between the
/// `controls` and `typing` layouts.
@MainActor
final class StripBar: NSObject {
  enum Mode { case controls, typing, native, dialog }

  /// Sizes in points. Compact is used when agents and a track both show,
  /// so everything still fits on the bar.
  private struct Metrics {
    let button: CGFloat
    let candidate: CGFloat
    let track: CGFloat
    let logo: CGFloat
  }
  // `candidate` is the narrowest a suggestion may get before one fewer shows.
  private static let regular = Metrics(button: 56, candidate: 110, track: 190, logo: 40)
  private static let small = Metrics(button: 44, candidate: 95, track: 150, logo: 34)

  var onItem: ((Item) -> Void)?
  var onCandidate: ((Int) -> Void)?
  var onAgent: ((Agent) -> Void)?
  var onTrack: (() -> Void)?
  var onApp: ((NSRunningApplication) -> Void)?
  /// The app icons were dragged into this order.
  var onAppsMove: (([NSRunningApplication]) -> Void)?
  /// A tap on one of the front app's buttons, by its index.
  var onAppAction: ((Int) -> Void)?
  var onCallButton: ((CallButton) -> Void)?
  /// The page holding `appControls` came into view.
  var onAppControlsShown: (() -> Void)?
  /// A tap on a dialog's button, by its index in the dialog.
  var onDialogButton: ((Int) -> Void)?
  /// stripbar's Control Strip button was tapped while the app's own bar showed.
  var onTrayTap: (() -> Void)?
  /// The bar changed what it shows, or was put up again, for test-facetime.sh.
  var onSwitch: ((String) -> Void)?
  /// A swipe on the clock while it switches Space.
  var onSpaceSwipe: ((_ left: Bool) -> Void)?
  /// A tap on a Space's number, counted from 0 at the left.
  var onSpaceTap: ((_ index: Int) -> Void)?
  /// A double tap on the clock.
  var onClockDoubleTap: (() -> Void)?
  /// A finger held still on the clock switched what a swipe does.
  var onSwipesSpacesChange: ((Bool) -> Void)?
  /// Whether a swipe on the clock switches Space rather than page.
  var swipesSpaces = false {
    didSet {
      for view in swipeViews { view.swipesSpaces = swipesSpaces }
      // The clock shows the numbers then; one row of them is enough.
      for view in spaceKeys { view.isHidden = swipesSpaces }
      if swipesSpaces != oldValue { fitRoom() }
    }
  }
  /// The Space showing and how many there are, shown on the clock and
  /// the `spaces` item.
  var space: (index: Int, count: Int)? {
    didSet {
      for view in swipeViews { view.space = space }
      for view in spaceKeys { view.space = space }
      // More or fewer numbers take more or less of the room.
      if space?.count != oldValue?.count, !spaceKeys.isEmpty { fitRoom() }
    }
  }
  var dndOn = false {
    didSet { for button in dndButtons { button.light(dndOn) } }
  }
  var muted = false {
    didSet { for button in muteButtons { button.light(muted) } }
  }
  /// Whether the suggestions are open, lighting the spelling button.
  var suggestionsOpen = false {
    didSet { for button in spellingButtons { button.light(suggestionsOpen) } }
  }
  /// Whether a text field has focus; the spelling button shows only then.
  var inTextField = false {
    didSet {
      guard inTextField != oldValue else { return }
      for button in spellingButtons { button.isHidden = !inTextField }
      fitRoom()
    }
  }
  /// Whether media is playing, shown on the play/pause button: pause while
  /// playing, play while paused, both when unknown.
  var playing: Bool? {
    didSet { for button in playPauseButtons { button.image = playPauseImage } }
  }
  /// The player other than Spotifast that the media keys control: its icon
  /// and whether it plays, on a play/pause button of its own while a track
  /// shows. While none does, it is on the play/pause button itself, and
  /// previous, play/pause and next (which reach it) move to the right end,
  /// where they would sit beside a track. Nil hides it.
  var otherPlayer: (icon: NSImage?, playing: Bool)? {
    didSet {
      for button in otherPlayPauseButtons {
        button.image = otherPlayPauseImage
        button.isHidden = otherPlayer == nil
      }
      for button in playPauseButtons { button.image = playPauseImage }
      guard (otherPlayer == nil) != (oldValue == nil) else { return }
      if track == nil { rebuild() } else { fitRoom() }
    }
  }
  var compact = false {
    didSet { if compact != oldValue { rebuild() } }
  }

  private static let trayIdentifier = NSTouchBarItem.Identifier("stripbar.tray")
  /// The 13-inch Touch Bar's width beside the Esc key, and the space it
  /// puts between items, both in points.
  private static let barWidth: CGFloat = 1004
  private static let itemSpacing: CGFloat = 8
  /// What the clock needs beside `apps`, which take the rest of the room.
  private static let clockWidth: CGFloat = 180
  /// The widest the clock's text gets: the countdown with three page dots.
  private static let clockText: CGFloat = 156

  private var layout: Layout
  // Presenting another system-modal bar shows the stock macOS bar for a
  // frame on the way, so there is one bar, presented once, holding one
  // item: a row of views per layout, and switching shows another row.
  private let touchBar = NSTouchBar()
  private var presented = false
  private let rows = NSView()
  private let controlsRow = NSStackView()
  private let typingRow = NSStackView()
  /// The `pages` after the first, which is `controls` or `typing`.
  private var pageRows: [NSStackView] = []
  private var pageNames: [[String]] = []
  /// The page showing, 0 being the first. Swiping on a `flex` area turns it.
  private var page = 0
  private var mode: Mode?
  /// Only a dialog's question and buttons, in place of everything else.
  private let dialogRow = NSStackView()
  private let dialogMessage = NSTextField(labelWithString: "")
  private let dialogButtons = NSStackView()
  private var dialogMessageWidth: NSLayoutConstraint?
  private var dialog: Dialog?
  /// At the right edge, next to the sensor, while a dialog wants a finger.
  private let touchID = TouchIDView()
  private let tray: NSCustomTouchBarItem
  private var items: [NSTouchBarItem.Identifier: Item] = [:]
  private var candidateButtons: [NSButton] = []
  private var typingNames: [String] = []
  private var controlsNames: [String] = []
  /// Width of each `flex` swipe area, and the items of the row it is in.
  private var swipeAreas: [(width: NSLayoutConstraint, row: [String])] = []
  private var swipeViews: [SwipeView] = []
  /// Each `spaces` item.
  private var spaceKeys: [SpaceNumbers] = []
  /// Each `apps` item, its width, and the items of the row it is in.
  private var appAreas: [(view: AppsView, width: NSLayoutConstraint, row: [String])] = []
  private var apps: [NSRunningApplication] = []
  /// Each `appControls` item, its width, and the items of the row it is in.
  private var controlAreas: [(view: AppControlsView, width: NSLayoutConstraint, row: [String])] = []
  private var controlsApp: NSRunningApplication?
  private var appActions: [AppAction] = []
  private var call: Call?
  /// The page showing before a call turned to the app controls.
  private var pageBeforeCall: Int?
  private var frontApp: pid_t?
  private var suggestionWidth: NSLayoutConstraint?
  private var shownCandidates = 0
  private var dndButtons: [NSButton] = []
  private var muteButtons: [NSButton] = []
  private var spellingButtons: [NSButton] = []
  private var playPauseButtons: [NSButton] = []
  private var otherPlayPauseButtons: [NSButton] = []
  // Both bars can hold these, so each keeps every copy up to date.
  private var agentStacks: [NSStackView] = []
  private var trackViews: [TrackView] = []
  private var agents: [Agent] = []
  private var track: Track?
  private var art: NSImage?

  private var metrics: Metrics { compact ? Self.small : Self.regular }

  init(layout: Layout, track: Track?) {
    self.layout = layout
    self.track = track
    tray = NSCustomTouchBarItem(identifier: Self.trayIdentifier)
    super.init()
    tray.view = NSButton(
      image: NSImage(systemSymbolName: "rectangle.split.3x1.fill", accessibilityDescription: "stripbar")!,
      target: self, action: #selector(trayTapped))
    NSTouchBarItem.addSystemTrayItem(tray)
    SBSetControlStripPresence(Self.trayIdentifier, true)
    SBSetSystemModalCloseBox(false)
    // Each step's temporary objects go before the next makes its own: the
    // heap never shrinks below the most it held at once.
    autoreleasepool {
      makeBar()
      rebuild()
    }
    autoreleasepool { show(.controls) }
  }

  private func makeBar() {
    let container = rows
    container.translatesAutoresizingMaskIntoConstraints = false
    // The room the layouts are fitted to (see `room`).
    container.widthAnchor.constraint(equalToConstant: Self.barWidth - 12).isActive = true
    container.heightAnchor.constraint(equalToConstant: 30).isActive = true
    for row in [controlsRow, typingRow] { add(row) }

    dialogMessage.font = .systemFont(ofSize: 14, weight: .medium)
    dialogMessage.lineBreakMode = .byTruncatingTail
    // As wide as its text, up to the room the buttons leave.
    dialogMessage.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    dialogMessageWidth = dialogMessage.widthAnchor.constraint(lessThanOrEqualToConstant: 0)
    dialogMessageWidth?.isActive = true
    dialogButtons.spacing = 6
    dialogRow.setViews([dialogMessage, dialogButtons], in: .leading)
    dialogRow.spacing = Self.itemSpacing
    dialogRow.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(dialogRow)
    // Centred on the bar, question and buttons together.
    NSLayoutConstraint.activate([
      dialogRow.centerXAnchor.constraint(equalTo: container.centerXAnchor),
      dialogRow.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      dialogRow.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor),
    ])
    touchID.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(touchID)
    NSLayoutConstraint.activate([
      touchID.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      touchID.centerYAnchor.constraint(equalTo: container.centerYAnchor),
    ])

    let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier("stripbar.main"))
    item.view = container
    touchBar.templateItems = [item]
    touchBar.defaultItemIdentifiers = [item.identifier]
  }

  /// Puts a row of items on the bar, filling it from the left.
  private func add(_ row: NSStackView) {
    row.spacing = Self.itemSpacing
    row.translatesAutoresizingMaskIntoConstraints = false
    rows.addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: rows.leadingAnchor),
      row.trailingAnchor.constraint(lessThanOrEqualTo: rows.trailingAnchor),
      row.topAnchor.constraint(equalTo: rows.topAnchor),
      row.bottomAnchor.constraint(equalTo: rows.bottomAnchor),
    ])
  }

  /// Shows only the dialog's question and buttons until `show` is called
  /// with another mode.
  func showDialog(_ dialog: Dialog) {
    if !dialog.looksLike(self.dialog) {
      // As wide as a title needs, within reason, and all of them fitting.
      let width = min(160, (Self.barWidth * 0.75) / CGFloat(dialog.buttons.count) - 6)
      dialogButtons.setViews(
        dialog.buttons.enumerated().map { index, item in
          let button = NSButton(title: item.title, target: self, action: #selector(dialogTapped))
          button.tag = index
          button.lineBreakMode = .byTruncatingTail
          // Blue whatever the accent colour: graphite's light grey makes
          // white text hard to read on the bar.
          button.bezelColor = item.isDefault ? .systemBlue : nil
          button.widthAnchor.constraint(equalToConstant: width).isActive = true
          return button
        }, in: .leading)
      dialogMessage.stringValue = dialog.message ?? ""
      let buttons = CGFloat(dialog.buttons.count) * (width + 6)
      // Centred, the row keeps clear of the Touch ID arrow on both sides.
      let arrow = dialog.touchID ? 2 * (TouchIDView.width + Self.itemSpacing) : 0
      dialogMessageWidth?.constant = max(0, Self.barWidth - buttons - arrow - 3 * Self.itemSpacing - 12)
    }
    self.dialog = dialog
    touchID.isHidden = !dialog.touchID
    show(.dialog)
  }

  func show(_ mode: Mode) {
    guard mode != self.mode else { return }
    let hidden = self.mode == .native || !presented
    Log.write("bar: \(self.mode.map { "\($0)" } ?? "-") -> \(mode)")
    self.mode = mode
    onSwitch?("\(mode)")
    if mode == .native {
      // Step aside so the app's own bar shows, with Apple's suggestions.
      if presented { NSTouchBar.minimizeSystemModalTouchBar(touchBar) }
      return
    }
    showRow()
    if hidden { present() }
  }

  /// The first page follows the focus, showing `controls` or `typing`; any
  /// other page stays as it is until swiped away. A dialog covers them all.
  private func showRow() {
    let onPage = mode == .controls || mode == .typing
    controlsRow.isHidden = mode != .controls || page > 0
    typingRow.isHidden = mode != .typing || page > 0
    for (index, row) in pageRows.enumerated() {
      row.isHidden = !onPage || page != index + 1
      // Made as the page is turned to and emptied once turned away from:
      // the first page shows nearly all the time, and the others' views
      // would hold about 3 MB.
      if page == index + 1, row.arrangedSubviews.isEmpty {
        for view in views(for: pageNames[index], page: index + 1) { row.addArrangedSubview(view) }
        fitRoom()
      } else if page != index + 1, !row.arrangedSubviews.isEmpty {
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        forgetRemovedViews()
      }
    }
    dialogRow.isHidden = mode != .dialog
    if mode != .dialog { touchID.isHidden = true }
  }

  /// Lets go of the views of a page that was emptied.
  private func forgetRemovedViews() {
    func kept<View: NSView>(_ views: [View]) -> [View] { views.filter { $0.superview != nil } }
    dndButtons = kept(dndButtons)
    muteButtons = kept(muteButtons)
    spellingButtons = kept(spellingButtons)
    playPauseButtons = kept(playPauseButtons)
    otherPlayPauseButtons = kept(otherPlayPauseButtons)
    agentStacks = kept(agentStacks)
    trackViews = kept(trackViews)
    swipeViews = kept(swipeViews)
    spaceKeys = kept(spaceKeys)
    swipeAreas = swipeAreas.filter { ($0.width.firstItem as? NSView)?.superview != nil }
    appAreas = appAreas.filter { $0.view.superview != nil }
    controlAreas = controlAreas.filter { $0.view.superview != nil }
  }

  /// Swiping left shows the next page, as on a phone's home screen, and
  /// past the last page comes back round to the first.
  func turnPage(left: Bool) {
    let count = pageRows.count + 1
    guard count > 1 else { return }
    // Turned away by hand, a call's page no longer turns back by itself.
    pageBeforeCall = nil
    turn(to: (page + (left ? 1 : count - 1)) % count)
  }

  private func turn(to page: Int) {
    self.page = page
    showRow()
    if showsAppControls { onAppControlsShown?() }
    let row = page == 0 ? (mode == .typing ? typingRow : controlsRow) : pageRows[page - 1]
    row.alphaValue = 0
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.2
      row.animator().alphaValue = 1
    }
  }

  /// Shows the bar again after something else, such as the screenshot
  /// toolbar or the login screen, replaced it.
  func reassert() {
    if mode != .native { present() }
  }

  func setSuggestions(_ suggestions: Suggestions?) {
    let candidates = (suggestions?.candidates ?? []).prefix(shownCandidates)
    for (index, button) in candidateButtons.enumerated() {
      button.isHidden = index >= candidates.count
      guard index < candidates.count else { continue }
      button.title = candidates[index].title
      button.bezelColor = suggestions?.corrective == true ? .systemRed.withAlphaComponent(0.55) : nil
    }
  }

  func setAgents(_ agents: [Agent]) {
    self.agents = agents
    for stack in agentStacks { fill(stack) }
    fitRoom()
  }

  func setAppControls(app: NSRunningApplication?, actions: [AppAction]) {
    controlsApp = app
    appActions = actions
    for area in controlAreas { area.view.show(app: app, actions: actions) }
  }

  /// Shows the call's controls; a call starting turns to their page, and
  /// ending turns back to the page that showed before, if it is still there.
  func setCall(_ call: Call?) {
    let started = call != nil && self.call == nil
    self.call = call
    for area in controlAreas { area.view.show(call: call) }
    guard let controls = appControlsPage else { return }
    if started, page != controls {
      pageBeforeCall = page
      turn(to: controls)
    } else if call == nil, let before = pageBeforeCall {
      pageBeforeCall = nil
      if page == controls { turn(to: before) }
    }
  }

  /// Whether a row holding `appControls` is in view.
  var showsAppControls: Bool {
    let names =
      switch mode {
      case .controls?: page == 0 ? controlsNames : pageNames[page - 1]
      case .typing?: page == 0 ? typingNames : pageNames[page - 1]
      default: [String]()
      }
    return names.contains("appControls")
  }

  private var appControlsPage: Int? {
    pageNames.firstIndex { $0.contains("appControls") }.map { $0 + 1 }
  }

  /// Whether the page turned to is the app controls page, even while
  /// stripbar has stepped aside for the app's own bar.
  var onAppControlsPage: Bool { page > 0 && page == appControlsPage }

  /// Goes back to the first page, out of the app controls page.
  func turnToFirstPage() {
    pageBeforeCall = nil
    if page != 0 { turn(to: 0) }
  }

  /// Turns to the app controls page, as a swipe would.
  func turnToAppControlsPage() {
    guard let controls = appControlsPage, page != controls else { return }
    pageBeforeCall = nil
    turn(to: controls)
  }

  func setApps(_ apps: [NSRunningApplication], front: pid_t?) {
    self.apps = apps
    frontApp = front
    for area in appAreas { area.view.show(apps, front: front) }
  }

  func setTrack(_ track: Track?, art: NSImage?) {
    let appeared = (track == nil) != (self.track == nil)
    self.track = track
    self.art = art
    for view in trackViews { view.show(track, art: art) }
    // The playback buttons move next to the track while one shows.
    if appeared { rebuild() } else { fitRoom() }
  }

  /// Gives the Touch Bar back to macOS, as when quitting.
  func remove() {
    dismiss()
    SBSetControlStripPresence(Self.trayIdentifier, false)
    NSTouchBarItem.removeSystemTrayItem(tray)
  }

  private func rebuild() {
    dndButtons = []
    muteButtons = []
    spellingButtons = []
    playPauseButtons = []
    otherPlayPauseButtons = []
    agentStacks = []
    trackViews = []
    let arranged = { [track, otherPlayer] (names: [String]) in
      if track != nil { return Self.playbackBesideTrack(names) }
      return otherPlayer == nil ? names : Self.playbackBesideTrack(names, track: false)
    }
    typingNames = arranged(layout.typing)
    controlsNames = arranged(layout.controls)
    pageNames = layout.pages.map(arranged)
    items = [:]
    for item in ([typingNames, controlsNames] + pageNames).joined().compactMap(Item.init(name:)) {
      items[item.identifier(compact: compact)] = item
    }
    suggestionWidth = nil
    swipeAreas = []
    swipeViews = []
    spaceKeys = []
    appAreas = []
    controlAreas = []
    controlsRow.setViews(views(for: controlsNames), in: .leading)
    typingRow.setViews(views(for: typingNames), in: .leading)
    for row in pageRows { row.removeFromSuperview() }
    // Empty until turned to; see `showRow`.
    pageRows = pageNames.map { _ in
      let row = NSStackView()
      add(row)
      return row
    }
    page = min(page, pageRows.count)
    fitRoom()
    showRow()
  }

  /// The layout with previous, play/pause and next moved to just after
  /// `nowPlaying`, so they sit beside the track they control, and
  /// `otherPlayPause` after them unless the layout places it. Without a
  /// track (`track` false) they sit at the right end after a gap, and
  /// play/pause wears the other player's icon instead of `otherPlayPause`.
  private static func playbackBesideTrack(_ names: [String], track hasTrack: Bool = true) -> [String] {
    let playback = ["previous", "playPause", "next"]
    guard let track = names.firstIndex(of: "nowPlaying") else { return names }
    let moved = names[..<track].filter(playback.contains)
    var rest = names.filter { !playback.contains($0) }
    // Taking them out can leave two gaps side by side.
    rest = rest.enumerated().filter { $0.offset == 0 || !($0.element == "gap" && rest[$0.offset - 1] == "gap") }.map(\.element)
    let after = rest.firstIndex(of: "nowPlaying")! + 1
    rest.insert(contentsOf: moved, at: after)
    guard hasTrack else {
      if !moved.isEmpty { rest.insert("gap", at: after) }
      return rest
    }
    if !names.contains("otherPlayPause") { rest.insert("otherPlayPause", at: after + moved.count) }
    return rest
  }
  private func present() {
    NSTouchBar.presentSystemModalTouchBar(
      touchBar, placement: layout.hideControlStrip ? 1 : 0, systemTrayItemIdentifier: Self.trayIdentifier)
    presented = true
    Log.write("bar: present (\(mode.map { "\($0)" } ?? "-"))")
    onSwitch?("present")
  }

  private func dismiss() {
    if presented { NSTouchBar.dismissSystemModalTouchBar(touchBar) }
    presented = false
  }

  /// The views of a row on the given page; `controls` and `typing` are both
  /// the first.
  private func views(for row: [String], page: Int = 0) -> [NSView] {
    row.compactMap { Item(name: $0).map { view(for: $0, in: row, page: page) } }
  }

  private func view(for item: Item, in row: [String], page: Int) -> NSView {
    switch item {
    case .media(let name) where Item.repeatingKeys.contains(name):
      let image = NSImage(systemSymbolName: Item.mediaKeys[name]!.symbol, accessibilityDescription: nil)!
      return sized(RepeatButton(image: image) { [unowned self] in self.onItem?(item) }, item: item)
    case .media(let name):
      let button = button(symbol: Item.mediaKeys[name]!.symbol, item: item)
      if name == "mute" {
        button.light(muted)
        muteButtons.append(button)
      }
      if name == "playPause" {
        button.image = playPauseImage
        playPauseButtons.append(button)
      }
      return button
    case .dnd:
      let button = button(symbol: "moon.fill", item: item)
      button.light(dndOn)
      dndButtons.append(button)
      return button
    case .function(let number):
      return button(title: "F\(number)", item: item)
    case .screenshot:
      return button(symbol: "camera.viewfinder", item: item)
    case .spaces:
      let view = SpaceNumbers(atStart: true) { [unowned self] index in self.onSpaceTap?(index) }
      view.space = space
      // Hidden, the row leaves out its spacing too.
      view.isHidden = swipesSpaces
      spaceKeys.append(view)
      return view
    case .suggestions:
      return suggestionView()
    case .spelling:
      let button = button(symbol: "textformat.abc", item: item)
      button.light(suggestionsOpen)
      // Hidden, the row leaves out its spacing too.
      button.isHidden = !inTextField
      spellingButtons.append(button)
      return button
    case .agents:
      let stack = NSStackView()
      stack.spacing = 6
      agentStacks.append(stack)
      fill(stack)
      return stack
    case .apps:
      let view = AppsView(width: metrics.logo) { [unowned self] in
        self.onApp?($0)
      } onMove: { [unowned self] in
        self.onAppsMove?($0)
      }
      view.show(apps, front: frontApp)
      let width = view.widthAnchor.constraint(equalToConstant: 0)
      width.isActive = true
      appAreas.append((view, width, row))
      return view
    case .appControls:
      let view = AppControlsView(buttonWidth: metrics.button)
      view.onAction = { [unowned self] in self.onAppAction?($0) }
      view.onCall = { [unowned self] in self.onCallButton?($0) }
      view.show(app: controlsApp, actions: appActions)
      view.show(call: call)
      let width = view.widthAnchor.constraint(equalToConstant: 0)
      width.isActive = true
      controlAreas.append((view, width, row))
      return view
    case .project:
      // The project's logo, rounded and sized like the agents' beside it.
      let logo = Bundle.main.url(forResource: "project", withExtension: "png", subdirectory: "logos")
        .flatMap(NSImage.init(contentsOf:)).map { Self.rounded($0, side: 22) }
      let button = logo.map { NSButton(image: $0, target: self, action: #selector(itemTapped)) }
        ?? NSButton(title: "P", target: self, action: #selector(itemTapped))
      button.identifier = NSUserInterfaceItemIdentifier(item.identifier(compact: compact).rawValue)
      button.widthAnchor.constraint(equalToConstant: metrics.logo).isActive = true
      return button
    case .claudeProjects:
      // Sized like the project's logo beside it.
      let image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)!
      let button = NSButton(image: image, target: self, action: #selector(itemTapped))
      button.identifier = NSUserInterfaceItemIdentifier(item.identifier(compact: compact).rawValue)
      button.widthAnchor.constraint(equalToConstant: metrics.logo).isActive = true
      return button
    case .projects:
      // A drive, not a folder, to tell it from Claude-Projects beside it.
      let image = NSImage(systemSymbolName: "externaldrive.fill", accessibilityDescription: nil)!
      let button = NSButton(image: image, target: self, action: #selector(itemTapped))
      button.identifier = NSUserInterfaceItemIdentifier(item.identifier(compact: compact).rawValue)
      button.widthAnchor.constraint(equalToConstant: metrics.logo).isActive = true
      return button
    case .nowPlaying:
      let view = TrackView(width: metrics.track) { [unowned self] in self.onTrack?() }
      trackViews.append(view)
      view.show(track, art: art)
      return view
    case .otherPlayPause:
      let button = button(symbol: "playpause.fill", item: item)
      button.image = otherPlayPauseImage
      // Hidden, the row leaves out its spacing too.
      button.isHidden = otherPlayer == nil
      otherPlayPauseButtons.append(button)
      return button
    case .flex:
      let view = SwipeView(page: page, of: pageNames.count + 1, atStart: row.first == "flex") { [unowned self] left in
        if self.swipesSpaces { self.onSpaceSwipe?(left) } else { self.turnPage(left: left) }
      } onHold: { [unowned self] in
        self.swipesSpaces.toggle()
        self.onSwipesSpacesChange?(self.swipesSpaces)
      } onDoubleTap: { [unowned self] in
        self.onClockDoubleTap?()
      } onSpaceTap: { [unowned self] index in
        self.onSpaceTap?(index)
      }
      view.swipesSpaces = swipesSpaces
      view.space = space
      swipeViews.append(view)
      let width = view.widthAnchor.constraint(equalToConstant: 0)
      width.isActive = true
      swipeAreas.append((width, row))
      return view
    case .gap:
      // Empty: the row's spacing on each side sets the group apart by 8
      // points, leaving the room to the clock.
      let gap = NSView()
      gap.widthAnchor.constraint(equalToConstant: 0).isActive = true
      return gap
    }
  }

  private func button(symbol: String, item: Item) -> NSButton {
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!
    return sized(NSButton(image: image, target: self, action: #selector(itemTapped)), item: item)
  }

  private var playPauseImage: NSImage {
    if track == nil, let image = otherPlayPauseImage { return image }
    let symbol = playing.map { $0 ? "pause.fill" : "play.fill" } ?? Item.mediaKeys["playPause"]!.symbol
    return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!
  }

  /// The other player's icon with pause beside it while it plays, play
  /// while paused.
  private var otherPlayPauseImage: NSImage? {
    guard let otherPlayer else { return nil }
    let symbol = NSImage(
      systemSymbolName: otherPlayer.playing ? "pause.fill" : "play.fill", accessibilityDescription: nil)!
    guard let icon = otherPlayer.icon,
      let mark = symbol.withSymbolConfiguration(.init(paletteColors: [.white]))
    else { return symbol }
    // Drawn into one image with the icon, the symbol is no longer a
    // template, so it is white as the bar's own symbols are.
    let side: CGFloat = 18
    let size = NSSize(width: side + 4 + mark.size.width, height: side)
    return NSImage(size: size, flipped: false) { _ in
      icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
      mark.draw(in: NSRect(origin: NSPoint(x: side + 4, y: (side - mark.size.height) / 2), size: mark.size))
      return true
    }
  }

  private func button(title: String, item: Item) -> NSButton {
    sized(NSButton(title: title, target: self, action: #selector(itemTapped)), item: item)
  }

  private func sized(_ button: NSButton, item: Item) -> NSButton {
    button.identifier = NSUserInterfaceItemIdentifier(item.identifier(compact: compact).rawValue)
    button.widthAnchor.constraint(equalToConstant: metrics.button).isActive = true
    return button
  }

  private func suggestionView() -> NSView {
    candidateButtons = (0..<layout.suggestionCount).map { index in
      let button = NSButton(title: "", target: self, action: #selector(candidateTapped))
      button.tag = index
      button.isHidden = true
      button.lineBreakMode = .byTruncatingTail
      return button
    }
    let stack = NSStackView(views: candidateButtons)
    stack.distribution = .fillEqually
    stack.spacing = 6
    // A fixed width keeps the controls beside it from moving as you type.
    suggestionWidth = stack.widthAnchor.constraint(equalToConstant: 0)
    suggestionWidth?.isActive = true
    fitRoom()
    return stack
  }

  /// Gives the suggestions whatever room the rest of the typing layout
  /// leaves, showing only as many as fit at a readable width, and gives
  /// the swipe areas the room left in a layout without suggestions.
  private func fitRoom() {
    let typingRoom = room(in: typingNames)
    shownCandidates = min(layout.suggestionCount, max(1, Int(typingRoom / metrics.candidate)))
    suggestionWidth?.constant = typingRoom
    for area in swipeAreas {
      let free = area.row.contains("suggestions") ? 0 : room(in: area.row)
      let flexes = CGFloat(area.row.filter { $0 == "flex" }.count)
      // Beside the apps the clock gets only what its text needs.
      let beside = area.row.contains("apps") || area.row.contains("appControls")
      area.width.constant = beside ? min(Self.clockWidth, free / (flexes + 1)) : free / flexes
    }
    for area in controlAreas {
      let free = room(in: area.row)
      let flexes = CGFloat(area.row.filter { $0 == "flex" }.count)
      area.width.constant = free - flexes * min(Self.clockWidth, free / (flexes + 1))
      area.view.room = area.width.constant
    }
    for area in appAreas {
      let free = room(in: area.row)
      let flexes = CGFloat(area.row.filter { $0 == "flex" }.count)
      area.width.constant = free - flexes * min(Self.clockWidth, free / (flexes + 1))
    }
  }

  /// Whether a track would leave the first page's clock too little room at
  /// the regular size, counting the spelling and other player's buttons as
  /// shown, so the size does not flip as they come and go.
  var trackCrowdsClock: Bool {
    room(in: Self.playbackBesideTrack(layout.controls), at: Self.regular, allShown: true) < Self.clockText
  }

  /// The bar's width minus every item but `suggestions`, `flex` and
  /// `apps`, which share what is left. `allShown` counts the items that
  /// come and go (spelling, the track, the other player) as showing.
  private func room(in names: [String], at metrics: Metrics? = nil, allShown: Bool = false) -> CGFloat {
    let metrics = metrics ?? self.metrics
    var used: CGFloat = 0
    var items = 0
    for item in names.compactMap(Item.init(name:)) {
      switch item {
      case .suggestions: continue
      case .flex, .apps, .appControls: break
      case .media, .dnd, .function, .screenshot: used += metrics.button
      case .spelling:
        guard inTextField || allShown else { continue }
        used += metrics.button
      case .project, .claudeProjects, .projects: used += metrics.logo
      case .agents:
        guard !agents.isEmpty else { continue }
        used += CGFloat(agents.count) * metrics.logo + CGFloat(agents.count - 1) * 6
      case .nowPlaying:
        guard track != nil || allShown else { continue }
        used += metrics.track
      case .otherPlayPause:
        guard otherPlayer != nil || allShown else { continue }
        used += metrics.button
      case .spaces:
        guard !swipesSpaces else { continue }
        used += SpaceNumbers.width(count: space?.count ?? 1)
      // No width of its own, only the item spacing counted below.
      case .gap: break
      }
      items += 1
    }
    return max(Self.barWidth - used - CGFloat(items) * Self.itemSpacing - 12, metrics.candidate)
  }

  private func fill(_ stack: NSStackView) {
    // Hidden, the row leaves out its spacing too.
    stack.isHidden = agents.isEmpty
    let views = stack.views.compactMap { $0 as? AgentView }
    // Usually only whether one is working changed.
    if views.map(\.agent.tty) == agents.map(\.tty), views.map(\.agent.harness) == agents.map(\.harness) {
      for (view, agent) in zip(views, agents) { view.show(busy: agent.busy) }
      return
    }
    stack.setViews(agents.map(agentView), in: .leading)
  }

  private func agentView(_ agent: Agent) -> NSView {
    AgentView(agent: agent, width: metrics.logo) { [unowned self] in self.onAgent?(agent) }
  }

  /// The image scaled to a square with rounded corners.
  static func rounded(_ image: NSImage, side: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
      NSBezierPath(roundedRect: rect, xRadius: side * 0.22, yRadius: side * 0.22).addClip()
      image.draw(in: rect)
      return true
    }
  }

  @objc private func itemTapped(_ sender: NSButton) {
    guard let raw = sender.identifier?.rawValue, let item = items[NSTouchBarItem.Identifier(raw)] else { return }
    onItem?(item)
  }

  @objc private func candidateTapped(_ sender: NSButton) {
    onCandidate?(sender.tag)
  }

  @objc private func dialogTapped(_ sender: NSButton) {
    onDialogButton?(sender.tag)
  }

  @objc private func trayTapped() {
    if mode == .native {
      show(.controls)
      onTrayTap?()
    } else {
      present()
    }
  }
}
