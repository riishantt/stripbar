import AppKit
import ApplicationServices

/// A button on the app controls page: what it shows and what a tap does.
struct AppAction {
  enum Perform {
    /// A shortcut such as "cmd+t", pressed in the app in front.
    case keys(String)
    /// A menu item by its path from the menu bar, such as ["File", "New Folder"].
    case menu([String])
    /// A menu item already found in the app's menus.
    case element(AXUIElement)
    /// A WhatsApp video call to a phone number, country code first.
    case videoCall(String)
    /// A button in the app's windows, by its accessibility identifier or
    /// its label (title or description), matched without case.
    case button(String)
  }

  let title: String
  /// An SF Symbol shown in place of the title.
  let symbol: String?
  let perform: Perform
  /// What its taps are counted under, for buttons read from the menus.
  var useKey: String?
  /// A menu item without a shortcut, shown only when the app has few others.
  var spare = false

  /// Actions by the names presets and layout.json use.
  static let named: [String: (title: String, symbol: String, keys: String)] = [
    "back": ("Back", "chevron.left", "cmd+["),
    "forward": ("Forward", "chevron.right", "cmd+]"),
    "reload": ("Reload", "arrow.clockwise", "cmd+r"),
    "newTab": ("New Tab", "plus", "cmd+t"),
    "closeTab": ("Close Tab", "xmark", "cmd+w"),
    "reopenTab": ("Reopen Tab", "arrow.uturn.backward", "cmd+shift+t"),
    "previousTab": ("Previous Tab", "chevron.left.2", "ctrl+shift+tab"),
    "nextTab": ("Next Tab", "chevron.right.2", "ctrl+tab"),
    "newWindow": ("New Window", "macwindow.badge.plus", "cmd+n"),
    "find": ("Find", "magnifyingglass", "cmd+f"),
    "newFolder": ("New Folder", "folder.badge.plus", "cmd+shift+n"),
    "getInfo": ("Get Info", "info.circle", "cmd+i"),
    "quickLook": ("Quick Look", "eye", "space"),
    "goToFolder": ("Go to Folder", "arrow.right.circle", "cmd+shift+g"),
    "trash": ("Move to Trash", "trash", "cmd+delete"),
    "splitRight": ("Split Right", "rectangle.split.2x1", "cmd+d"),
    "splitDown": ("Split Down", "rectangle.split.1x2", "cmd+shift+d"),
  ]

  init(title: String, symbol: String?, perform: Perform, useKey: String? = nil) {
    self.title = title
    self.symbol = symbol
    self.perform = perform
    self.useKey = useKey
  }

  init?(named name: String) {
    guard let action = Self.named[name] else { return nil }
    self.init(title: action.title, symbol: action.symbol, perform: .keys(action.keys))
  }

  static let browsers: Set<String> = [
    "com.brave.Browser", "com.brave.Browser.beta", "com.google.Chrome", "net.imput.helium",
    "company.thebrowser.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "org.chromium.Chromium",
    "com.apple.Safari", "org.mozilla.firefox",
  ]

  /// The built-in buttons for an app; nil for an app without them, whose
  /// buttons are read from its menus.
  static func preset(for bundleID: String) -> [AppAction]? {
    let names: [String]
    if browsers.contains(bundleID) {
      names = ["back", "forward", "reload", "previousTab", "nextTab", "newTab", "closeTab", "reopenTab"]
    } else {
      switch bundleID {
      case "com.apple.finder":
        names = ["back", "forward", "newWindow", "newFolder", "getInfo", "quickLook", "goToFolder", "trash"]
      case "com.mitchellh.ghostty":
        names = ["newTab", "closeTab", "previousTab", "nextTab", "splitRight", "splitDown"]
      default:
        return nil
      }
    }
    return names.compactMap(AppAction.init(named:))
  }

  /// An action in layout.json: a name such as "newTab", or an object with a
  /// `title`, an optional SF Symbol `symbol`, and either `key` ("cmd+d") or
  /// `menu` (["File", "New Folder"]) or `button` (a button in the app's
  /// window, by label or identifier) or, in WhatsApp, `videoCall`
  /// ("919876543210").
  struct Spec: Codable, Equatable {
    var name: String?
    var title: String?
    var symbol: String?
    var key: String?
    var menu: [String]?
    var button: String?
    var videoCall: String?

    private enum CodingKeys: String, CodingKey { case title, symbol, key, menu, button, videoCall }

    init(from decoder: any Decoder) throws {
      if let name = try? decoder.singleValueContainer().decode(String.self) {
        self.name = name
        return
      }
      let c = try decoder.container(keyedBy: CodingKeys.self)
      title = try c.decodeIfPresent(String.self, forKey: .title)
      symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
      key = try c.decodeIfPresent(String.self, forKey: .key)
      menu = try c.decodeIfPresent([String].self, forKey: .menu)
      button = try c.decodeIfPresent(String.self, forKey: .button)
      videoCall = try c.decodeIfPresent(String.self, forKey: .videoCall)
    }

    func encode(to encoder: any Encoder) throws {
      if let name {
        var c = encoder.singleValueContainer()
        return try c.encode(name)
      }
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encodeIfPresent(title, forKey: .title)
      try c.encodeIfPresent(symbol, forKey: .symbol)
      try c.encodeIfPresent(key, forKey: .key)
      try c.encodeIfPresent(menu, forKey: .menu)
      try c.encodeIfPresent(button, forKey: .button)
      try c.encodeIfPresent(videoCall, forKey: .videoCall)
    }

    var action: AppAction? {
      if let name { return AppAction(named: name) }
      if let key { return AppAction(title: title ?? key, symbol: symbol, perform: .keys(key)) }
      if let menu, let last = menu.last { return AppAction(title: title ?? last, symbol: symbol, perform: .menu(menu)) }
      if let button { return AppAction(title: title ?? button, symbol: symbol, perform: .button(button)) }
      if let videoCall {
        return AppAction(title: title ?? "Video Call", symbol: symbol, perform: .videoCall(videoCall))
      }
      return nil
    }
  }
}

/// The buttons for the app in front: those layout.json gives it, else its
/// preset, else the items of its menus that have a shortcut, the ones
/// tapped most first. Only the ones that can be used now show: a greyed
/// out menu item or a button not in the window is left off.
@MainActor
final class AppControlsWatcher {
  private(set) var app: NSRunningApplication?
  /// The buttons that show.
  private(set) var actions: [AppAction] = []
  /// Every button the app could have, shown or not.
  private var candidates: [AppAction] = []
  var custom: [String: [AppAction.Spec]] = [:]
  /// Menus are read again when the app comes forward after this long.
  private static let menuAge: TimeInterval = 30
  private var menus: [pid_t: (read: Date, actions: [AppAction])] = [:]
  /// The window buttons `.button` actions found, by the name they asked for.
  private var windowButtons: [String: AXUIElement] = [:]
  /// Taps on buttons read from menus, by app and menu item. Kept across launches.
  private var uses = UserDefaults.standard.dictionary(forKey: "menuUses") as? [String: Int] ?? [:]
  /// Below this many usable shortcut items, menu items without one show too.
  private static let fewItems = 4
  /// No more than this many fit on the bar, so no more are checked.
  private static let mostShown = 20

  /// Window and Help are the same everywhere.
  private static let skippedMenus: Set<String> = ["Window", "Help"]
  private static let skippedItems: Set<String> = [
    "Close All", "Close Window", "Minimize", "Minimize All", "Minimise", "Minimise All", "Zoom", "Page Setup…",
    "Hide", "Quit", "Customize Control Strip…", "Customise Control Strip…", "Customize Touch Bar…",
    "Customise Touch Bar…",
  ]
  /// Edit's items every app has, which the keyboard already does. The rest
  /// of Edit (Messages' Reply and Tapback, say) are the app's own.
  private static let standardEdit: Set<String> = [
    "Cut", "Copy", "Paste", "Paste and Match Style", "Paste Style", "Delete", "Select All", "Start Dictation",
    "Start Dictation…", "Stop Dictation", "Emoji & Symbols",
  ]

  /// Whether the app in front has no buttons yet: an app just launched may
  /// not have built its menus, and is asked again.
  var hasNone: Bool { candidates.isEmpty }

  /// Reads the buttons for the app in front, or the one just activated
  /// (which the workspace may not report as in front yet), and which of
  /// them can be used now. True when the ones shown changed.
  func update(for activated: NSRunningApplication? = nil) -> Bool {
    guard let front = activated ?? NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else {
      return false
    }
    let id = front.bundleIdentifier ?? ""
    let fromMenus = custom[id] == nil && AppAction.preset(for: id) == nil
    var candidates =
      if let specs = custom[id] { specs.compactMap(\.action) }
      else if let preset = AppAction.preset(for: id) { preset }
      else { menuActions(of: front) }
    var stale = false
    var actions = usable(candidates, in: front, stale: &stale)
    // The app rebuilt its menus (SwiftUI apps do), so the items read
    // before are gone; they are read again.
    if stale, fromMenus {
      menus[front.processIdentifier] = nil
      candidates = menuActions(of: front)
      actions = usable(candidates, in: front, stale: &stale)
    }
    let same = front.processIdentifier == app?.processIdentifier && actions.map(\.title) == self.actions.map(\.title)
    app = front
    self.candidates = candidates
    self.actions = actions
    return !same
  }

  /// The candidates that can be used now, in order: menu items not greyed
  /// out, buttons in the window. Items without a shortcut come after the
  /// rest, and only when the rest are few. `stale` is set when a menu item
  /// read before no longer exists.
  private func usable(_ candidates: [AppAction], in app: NSRunningApplication, stale: inout Bool) -> [AppAction] {
    let wanted = candidates.compactMap { if case .button(let name) = $0.perform { name } else { nil } }
    windowButtons = wanted.isEmpty ? [:] : findButtons(wanted, in: app)
    var shown: [AppAction] = []
    var spares: [AppAction] = []
    for action in candidates where shown.count + spares.count < Self.mostShown {
      let state: Bool? =
        switch action.perform {
        case .keys, .videoCall: true
        case .menu(let path): menuItem(path, in: app).map { AX.enabled($0) } ?? false
        case .button(let name): windowButtons[name].map { AX.enabled($0, unknown: true) } ?? false
        case .element(let item): AX.enabledState(item)
        }
      if state == nil { stale = true }
      guard state == true else { continue }
      if action.spare { spares.append(action) } else { shown.append(action) }
    }
    return shown.count < Self.fewItems ? shown + spares : shown
  }

  func perform(_ action: AppAction) {
    switch action.perform {
    case .keys(let keys): Keys.shortcut(keys)
    case .element(let item): AXUIElementPerformAction(item, kAXPressAction as CFString)
    case .menu(let path): if let app { pressMenu(path, in: app) }
    case .videoCall(let number): if let app { videoCall(number, in: app) }
    case .button(let name):
      guard let app, let button = windowButtons[name] ?? findButtons([name], in: app)[name] else { break }
      AXUIElementPerformAction(button, kAXPressAction as CFString)
    }
    // Counted now, but the buttons move only when the menus are read again,
    // never under the finger.
    guard let key = action.useKey else { return }
    uses[key, default: 0] += 1
    UserDefaults.standard.set(uses, forKey: "menuUses")
  }

  private func menuActions(of app: NSRunningApplication) -> [AppAction] {
    let pid = app.processIdentifier
    if let cached = menus[pid], Date().timeIntervalSince(cached.read) < Self.menuAge { return cached.actions }
    let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
    menus = menus.filter { running.contains($0.key) }

    let ax = AXUIElementCreateApplication(pid)
    // A hung app must not stall the Touch Bar.
    AXUIElementSetMessagingTimeout(ax, 0.2)
    guard let bar = AX.element(ax, kAXMenuBarAttribute) else { return [] }
    let id = app.bundleIdentifier ?? app.localizedName ?? ""
    var found: [AppAction] = []
    var spares: [AppAction] = []
    // Alternates (shown with Option held) share a shortcut with the item
    // they stand in for; only the first counts.
    var shortcuts = Set<String>()
    // The first two are the Apple menu and the app's own menu.
    for menu in AX.children(bar).dropFirst(2) {
      let values = AX.values(menu, [kAXTitleAttribute, kAXChildrenAttribute])
      guard let title = values[0] as? String, !Self.skippedMenus.contains(title),
        let list = (values[1] as? [AXUIElement])?.first
      else { continue }
      for item in AX.children(list) {
        let values = AX.values(item, [
          kAXTitleAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdVirtualKeyAttribute,
          kAXMenuItemCmdModifiersAttribute, kAXChildrenAttribute,
        ])
        guard let name = values[0] as? String, !name.isEmpty, !Self.skippedItems.contains(name),
          title != "Edit" || !Self.isStandardEdit(name),
          // An item opening a submenu does nothing itself.
          (values[4] as? [AXUIElement] ?? []).isEmpty
        else { continue }
        let char = values[1] as? String ?? ""
        let key = values[2] as? Int
        var action = AppAction(title: name, symbol: nil, perform: .element(item), useKey: "\(id) \(title) > \(name)")
        if !char.isEmpty || key != nil {
          guard shortcuts.insert("\(char) \(key ?? -1) \(values[3] as? Int ?? 0)").inserted else { continue }
          found.append(action)
        } else {
          // Alternates without a shortcut share their item's title instead.
          action.spare = true
          spares.append(action)
        }
      }
    }
    // The ones tapped most come first; the rest keep the menus' order.
    let rank = { (action: AppAction) in -(self.uses[action.useKey ?? ""] ?? 0) }
    let ranked = { (list: [AppAction]) in
      list.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    let names = Set(found.map(\.title))
    var seen = Set<String>()
    let extra = spares.filter { !names.contains($0.title) && seen.insert($0.title).inserted }
    let actions = ranked(found) + ranked(extra)
    // An app just launched may not have built its menus yet; it is asked again.
    if !actions.isEmpty { menus[pid] = (Date(), actions) }
    return actions
  }

  private static func isStandardEdit(_ name: String) -> Bool {
    // Undo and Redo name what they undo: "Undo Typing".
    standardEdit.contains(name) || name.hasPrefix("Undo") || name.hasPrefix("Redo")
  }

  /// The buttons in the app's windows with these identifiers or labels.
  private func findButtons(_ names: [String], in app: NSRunningApplication) -> [String: AXUIElement] {
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.2)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value)
    let wanted = Dictionary(names.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    var found: [String: AXUIElement] = [:]
    for window in value as? [AXUIElement] ?? [] {
      AX.walk(window, budget: 600) { element, label, identifier in
        for key in [identifier.lowercased(), label] {
          if let name = wanted[key], found[name] == nil { found[name] = element }
        }
        return found.count == wanted.count
      }
      if found.count == wanted.count { break }
    }
    return found
  }

  /// Opens the number's chat in WhatsApp, then presses Chat > Video Call
  /// once that chat is open. The open chat is closed first, so the item is
  /// enabled again only for the new one and never calls whoever was open.
  private func videoCall(_ number: String, in app: NSRunningApplication) {
    let digits = number.filter(\.isNumber)
    guard !digits.isEmpty, let url = URL(string: "whatsapp://send?phone=\(digits)") else { return }
    let call = ["Chat", "Video Call"]
    if let close = menuItem(["Chat", "Close Chat"], in: app), AX.enabled(close) {
      AXUIElementPerformAction(close, kAXPressAction as CFString)
    }
    // Up to 6 s: 2 for the old chat to close (else nothing is called), the
    // rest for the new one to open.
    func wait(_ checks: Int, opened: Bool) {
      guard checks < 30, opened || checks < 10 else { return }
      let item = menuItem(call, in: app)
      let enabled = item.map { AX.enabled($0) } ?? false
      if opened, enabled, let item {
        AXUIElementPerformAction(item, kAXPressAction as CFString)
        return
      }
      if !opened, !enabled { NSWorkspace.shared.open(url) }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { wait(checks + 1, opened: opened || !enabled) }
    }
    wait(0, opened: false)
  }

  /// Presses the menu item at the path.
  private func pressMenu(_ path: [String], in app: NSRunningApplication) {
    if let node = menuItem(path, in: app) { AXUIElementPerformAction(node, kAXPressAction as CFString) }
  }

  /// The menu item at the path, matching titles without case, a trailing
  /// ellipsis or the invisible left-to-right mark WhatsApp starts its with.
  private func menuItem(_ path: [String], in app: NSRunningApplication) -> AXUIElement? {
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.2)
    let plain = { (title: String) in
      title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "…. \u{200E}"))
    }
    var node = AX.element(ax, kAXMenuBarAttribute)
    for (depth, title) in path.enumerated() {
      // Below the menu bar each item's children are one menu holding the items.
      let items = depth == 0 ? node.map(AX.children) : node.flatMap { AX.children($0).first }.map(AX.children)
      node = items?.first { (AX.string($0, kAXTitleAttribute)).map(plain) == plain(title) }
    }
    return node
  }
}

/// Accessibility reads shared by the app controls and the call watcher.
enum AX {
  static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  static func children(_ element: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
    return value as? [AXUIElement] ?? []
  }

  /// Whether a menu item can be chosen now, rather than greyed out;
  /// `unknown` for an element that does not say.
  static func enabled(_ element: AXUIElement, unknown: Bool = false) -> Bool {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value)
    return value as? Bool ?? unknown
  }

  /// Whether the element is enabled, or nil when it no longer exists.
  static func enabledState(_ element: AXUIElement) -> Bool? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value)
    if result == .invalidUIElement { return nil }
    return value as? Bool ?? false
  }

  /// Visits each button under the element with its label (title or
  /// description, lowercased) and identifier, until `visit` returns true
  /// or the budget runs out.
  static func walk(_ root: AXUIElement, budget: Int, visit: (AXUIElement, String, String) -> Bool) {
    var budget = budget
    var stack = [root]
    let buttons: Set<String> = [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, "AXToggle"]
    while let node = stack.popLast(), budget > 0 {
      budget -= 1
      let values = Self.values(node, [
        kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute, kAXIdentifierAttribute,
      ])
      if buttons.contains(values[0] as? String ?? "") {
        let title = values[1] as? String ?? ""
        let label = (title.isEmpty ? values[2] as? String : title) ?? ""
        let identifier = values[4] as? String ?? ""
        if !label.isEmpty || !identifier.isEmpty, visit(node, label.lowercased(), identifier) { return }
      }
      // Reversed so the walk goes in screen order, first child first.
      stack.append(contentsOf: (values[3] as? [AXUIElement] ?? []).reversed())
    }
  }

  static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value as? String
  }

  /// Several attributes in one round trip to the app, nil for each it lacks.
  static func values(_ element: AXUIElement, _ attributes: [String]) -> [Any?] {
    var values: CFArray?
    AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(), &values)
    let found = values as? [Any] ?? []
    return attributes.indices.map { index in
      guard index < found.count else { return nil }
      // A missing attribute comes back as an AXValue wrapping the error.
      let value = found[index] as CFTypeRef
      return CFGetTypeID(value) == AXValueGetTypeID() ? nil : found[index]
    }
  }
}

/// The app controls page: a call's controls while one is on, then the icon
/// of the app in front and its buttons, as many as fit.
final class AppControlsView: NSStackView {
  var onAction: ((Int) -> Void)?
  var onCall: ((CallButton) -> Void)?
  /// The width it may fill.
  var room: CGFloat = 0 {
    didSet { if room != oldValue { refill() } }
  }
  private var app: NSRunningApplication?
  private var actions: [AppAction] = []
  private var call: Call?
  private let buttonWidth: CGFloat
  private var clock: Timer?
  private weak var elapsed: NSTextField?
  /// How wide the buttons are together, spacing included.
  private var contentWidth: CGFloat = 0

  init(buttonWidth: CGFloat) {
    self.buttonWidth = buttonWidth
    super.init(frame: .zero)
    spacing = 8
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  func show(app: NSRunningApplication?, actions: [AppAction]) {
    self.app = app
    self.actions = actions
    refill()
  }

  func show(call: Call?) {
    self.call = call
    refill()
  }

  private func refill() {
    var views: [NSView] = []
    var used: CGFloat = 0
    func add(_ view: NSView, width: CGFloat) -> Bool {
      let needed = width + (views.isEmpty ? 0 : spacing)
      guard used + needed <= room else { return false }
      view.widthAnchor.constraint(equalToConstant: width).isActive = true
      views.append(view)
      used += needed
      return true
    }

    clock?.invalidate()
    clock = nil
    if let call {
      let label = DigitLabel(labelWithString: "")
      label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
      elapsed = label
      _ = add(Self.labelled(icon(of: call.app), label), width: 84)
      tickClock()
      clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.tickClock() }
      }
      // A browser tab's buttons are looked for only once tapped.
      if call.mute != nil || call.inBrowser {
        let mute = button(symbol: call.muted == true ? "mic.slash.fill" : "mic.fill", action: #selector(muteTapped))
        mute.light(call.muted == true)
        _ = add(mute, width: buttonWidth)
      }
      if call.camera != nil || call.inBrowser {
        let camera = button(
          symbol: call.cameraOff == true ? "video.slash.fill" : "video.fill", action: #selector(cameraTapped))
        camera.light(call.cameraOff == true)
        _ = add(camera, width: buttonWidth)
      }
      let end = NSButton(title: "End", image: NSImage(systemSymbolName: "phone.down.fill", accessibilityDescription: nil)!,
        target: self, action: #selector(endTapped))
      end.imagePosition = .imageLeading
      end.bezelColor = .systemRed
      _ = add(end, width: 96)
      // Set apart from the app's own buttons.
      _ = add(NSView(), width: 8)
    }
    if let app {
      let icon = NSImageView(image: icon(of: app))
      _ = add(icon, width: 26)
    }
    for (index, action) in actions.enumerated() {
      let button: NSButton
      let width: CGFloat
      if let symbol = action.symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: action.title) {
        button = NSButton(image: image, target: self, action: #selector(actionTapped))
        width = buttonWidth
      } else {
        button = NSButton(title: action.title, target: self, action: #selector(actionTapped))
        button.lineBreakMode = .byTruncatingTail
        let text = (action.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 15)]).width
        width = min(150, max(buttonWidth, ceil(text) + 24))
      }
      button.tag = index
      guard add(button, width: width) else { break }
    }
    contentWidth = used
    setViews(views, in: .leading)
    needsLayout = true
  }

  /// Centres the buttons on the bar, as near as the room allows: the view
  /// itself starts after the clock, so centring within it would sit them
  /// off to one side.
  override func layout() {
    super.layout()
    guard let bar = window?.contentView else { return }
    let frame = convert(bounds, to: bar)
    let pad = max(0, min(bounds.width - contentWidth, bar.bounds.midX - frame.minX - contentWidth / 2))
    if abs(edgeInsets.left - pad) > 0.5 { edgeInsets.left = pad }
  }

  private func icon(of app: NSRunningApplication) -> NSImage {
    let icon = app.icon?.copy() as? NSImage ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    icon.size = NSSize(width: 22, height: 22)
    return icon
  }

  /// The icon with the label beside it.
  private static func labelled(_ icon: NSImage, _ label: NSTextField) -> NSView {
    let stack = NSStackView(views: [NSImageView(image: icon), label])
    stack.spacing = 6
    return stack
  }

  private func tickClock() {
    guard let call else { return }
    let seconds = Int(Date().timeIntervalSince(call.since))
    elapsed?.stringValue = seconds >= 3600
      ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
      : String(format: "%d:%02d", seconds / 60, seconds % 60)
  }

  private func button(symbol: String, action: Selector) -> NSButton {
    NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!, target: self, action: action)
  }

  @objc private func actionTapped(_ sender: NSButton) { onAction?(sender.tag) }
  @objc private func muteTapped() { onCall?(.mute) }
  @objc private func cameraTapped() { onCall?(.camera) }
  @objc private func endTapped() { onCall?(.end) }
}
