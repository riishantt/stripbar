import Foundation

/// What the Touch Bar shows, read from `layout.json`. Any key left out of the
/// file keeps its default, so the file only needs the parts you change.
struct Layout: Codable, Equatable {
  /// Shown whenever no text field has focus.
  var controls = [
    "flex", "spelling",
    "mute", "volumeDown", "volumeUp", "gap",
    "brightnessDown", "brightnessUp", "gap",
    "previous", "playPause", "next", "gap",
    "f5", "dnd", "screenshot",
    "nowPlaying",
  ]
  /// Shown while you type in a text field, once `spelling` opens the
  /// suggestions. They take the place of volume and brightness; the rest stays.
  var typing = [
    "spelling", "suggestions", "gap",
    "previous", "playPause", "next", "gap",
    "f5", "dnd", "screenshot", "flex",
    "nowPlaying",
  ]
  /// More pages, after the first (`controls` or `typing`), reached by
  /// swiping on a `flex` area. Each needs a `flex` to swipe back on.
  var pages = [
    ["flex", "spaces", "apps", "claudeProjects", "projects", "agents"],
    ["flex", "appControls"],
  ]
  /// Buttons for an app, by bundle ID, in place of its preset or the ones
  /// read from its menus. See `AppAction.Spec`.
  var appControls: [String: [AppAction.Spec]] = [:]
  /// Apps whose own Touch Bar shows in place of stripbar while they are in
  /// front during one of their calls, by bundle ID. Needs the Touch Bar set
  /// to show App Controls (Keyboard settings) for their buttons to show.
  var ownBarDuringCalls = ["com.apple.FaceTime"]
  var suggestionCount = 4
  /// The folder the `project` button opens a Ghostty tab in.
  var projectFolder = "/Volumes/Projects/Evarith-Main/Evarith"
  /// The folder the `claudeProjects` button opens a Ghostty tab in.
  var claudeProjectsFolder = "/Library/Rishant/Claude-Projects"
  /// The folder the `projects` button opens a Ghostty tab in.
  var projectsFolder = "/Volumes/Projects"
  /// Take the whole bar, covering the Control Strip on the right.
  var hideControlStrip = true
  /// Shortcuts (Shortcuts app) the `dnd` button runs to turn Focus on and off.
  var dndOnShortcut = "Mac Focus On"
  var dndOffShortcut = "Mac Focus Off"
  /// Terminals. Their accessibility caret is not the shell's cursor, so
  /// suggestions there come from the keys you typed since the last Enter,
  /// click or arrow key.
  var terminalApps = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
    "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty", "co.zeit.hyper",
  ]

  init() {}

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let d = Layout()
    controls = try c.decodeIfPresent([String].self, forKey: .controls) ?? d.controls
    typing = try c.decodeIfPresent([String].self, forKey: .typing) ?? d.typing
    pages = try c.decodeIfPresent([[String]].self, forKey: .pages) ?? d.pages
    appControls = try c.decodeIfPresent([String: [AppAction.Spec]].self, forKey: .appControls) ?? d.appControls
    ownBarDuringCalls = try c.decodeIfPresent([String].self, forKey: .ownBarDuringCalls) ?? d.ownBarDuringCalls
    suggestionCount = try c.decodeIfPresent(Int.self, forKey: .suggestionCount) ?? d.suggestionCount
    projectFolder = try c.decodeIfPresent(String.self, forKey: .projectFolder) ?? d.projectFolder
    claudeProjectsFolder =
      try c.decodeIfPresent(String.self, forKey: .claudeProjectsFolder) ?? d.claudeProjectsFolder
    projectsFolder = try c.decodeIfPresent(String.self, forKey: .projectsFolder) ?? d.projectsFolder
    hideControlStrip = try c.decodeIfPresent(Bool.self, forKey: .hideControlStrip) ?? d.hideControlStrip
    dndOnShortcut = try c.decodeIfPresent(String.self, forKey: .dndOnShortcut) ?? d.dndOnShortcut
    dndOffShortcut = try c.decodeIfPresent(String.self, forKey: .dndOffShortcut) ?? d.dndOffShortcut
    terminalApps = try c.decodeIfPresent([String].self, forKey: .terminalApps) ?? d.terminalApps
  }

  static let url = URL.applicationSupportDirectory.appending(path: "stripbar/layout.json")

  /// Reads the layout, writing the defaults first if there is no file yet.
  static func load() throws -> Layout {
    guard FileManager.default.fileExists(atPath: url.path) else {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      try encoder.encode(Layout()).write(to: url)
      return Layout()
    }
    return try JSONDecoder().decode(Layout.self, from: Data(contentsOf: url))
  }

  /// Every row of items the bar can show.
  var rows: [[String]] { [controls, typing] + pages }

  /// Names in `controls`, `typing` or `pages` that are not a known item.
  var unknownItems: [String] {
    rows.joined().filter { Item(name: $0) == nil }
      + appControls.values.joined().compactMap(\.name).filter { AppAction.named[$0] == nil }
  }
}
