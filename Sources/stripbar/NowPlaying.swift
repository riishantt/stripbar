import AppKit

struct Track: Equatable, Sendable {
  let title: String
  let artist: String
  let artURL: URL?
  let playing: Bool
}

/// What Spotifast is playing, asked of the running app through its
/// `now-playing` command. Nothing when Spotifast is not running.
@MainActor
final class NowPlayingWatcher {
  static let bundleID = "rocks.spotifast.Spotifast"

  var onChange: (() -> Void)?
  private(set) var track: Track?
  private(set) var art: NSImage?
  private var asking = false

  func poll() {
    guard !asking else { return }
    guard let spotifast = executable else { return update(nil) }
    asking = true
    let process = Process()
    process.executableURL = spotifast
    process.arguments = ["now-playing", "--raw"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { [weak self] _ in
      let reply = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      let track = Self.parse(reply)
      Task { @MainActor in
        self?.asking = false
        self?.update(track)
      }
    }
    do { try process.run() } catch { asking = false }
  }

  /// Asks once and waits for the answer, so the bar can be built with the
  /// track in place: one appearing later builds every row again, and the
  /// first rows freed leave the heap's pages part used.
  func pollAndWait() {
    guard let spotifast = executable else { return }
    let process = Process()
    process.executableURL = spotifast
    process.arguments = ["now-playing", "--raw"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    do { try process.run() } catch { return }
    // It answers in about 15 ms; a hung Spotifast must not hold up launch.
    guard done.wait(timeout: .now() + 0.5) == .success else { return process.terminate() }
    update(Self.parse(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)))
  }

  /// Spotifast's own commands for the playback buttons, so the buttons
  /// beside its track control it whatever else is playing.
  static let commands = ["previous": "previous", "playPause": "play-pause", "next": "next"]

  /// Runs one of `commands`, then asks again what is playing so the bar
  /// follows at once.
  func send(_ command: String) {
    guard let spotifast = executable else { return }
    let process = Process()
    process.executableURL = spotifast
    process.arguments = [command]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { [weak self] _ in
      Task { @MainActor in self?.poll() }
    }
    try? process.run()
  }

  /// Brings Spotifast's window forward.
  func show() {
    guard let spotifast = executable else { return }
    let process = Process()
    process.executableURL = spotifast
    process.arguments = ["show"]
    try? process.run()
  }

  private var executable: URL? {
    NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first?.executableURL
  }

  /// The tab-separated reply: state, title, artists, album, position_ms,
  /// duration_ms, volume, shuffle, repeat, art_url, saved, device.
  private nonisolated static func parse(_ reply: String) -> Track? {
    let fields = reply.trimmingCharacters(in: .newlines).components(separatedBy: "\t")
    guard fields.count >= 10, fields[0] == "playing" || fields[0] == "paused" else { return nil }
    // Spotify's CDN names the size in the path: ask for 64 px rather than
    // 640, as the art shows at 24 points.
    let art = fields[9].replacingOccurrences(of: "/ab67616d0000b273", with: "/ab67616d00004851")
    return Track(title: fields[1], artist: fields[2], artURL: URL(string: art), playing: fields[0] == "playing")
  }

  private func update(_ new: Track?) {
    guard new != track else { return }
    let artChanged = new?.artURL != track?.artURL
    track = new
    if artChanged {
      art = nil
      if let url = new?.artURL { loadArt(url) }
    }
    onChange?()
  }

  private func loadArt(_ url: URL) {
    Task {
      guard let (data, _) = try? await URLSession.shared.data(from: url),
        let image = NSImage(data: data), track?.artURL == url
      else { return }
      art = image
      onChange?()
    }
  }
}

/// Which app the media keys control (Spotifast, Music, a browser or any
/// other player) and whether it is playing. macOS answers that only for its
/// own programs, so the bundled MediaState library asks from inside
/// /usr/bin/perl and prints each change; see Helper/MediaState.m.
@MainActor
final class PlaybackWatcher {
  var onChange: (() -> Void)?
  /// Nil until the helper answers, or when it cannot run.
  private(set) var playing: Bool?
  /// The bundle ID of the app playing; nil when there is none or nothing
  /// is known.
  private(set) var app: String?
  private var process: Process?

  private static let script = """
    require DynaLoader;
    my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
    DynaLoader::dl_install_xsub("main::watch", DynaLoader::dl_find_symbol($lib, "stripbar_watch"));
    watch();
    """

  func start() {
    guard process == nil, let library = Bundle.main.privateFrameworksURL?.appending(path: "MediaState.dylib"),
      FileManager.default.fileExists(atPath: library.path)
    else { return }
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/perl")
    process.arguments = ["-e", Self.script, library.path]
    // Never written to: the helper quits when stripbar does and this closes.
    process.standardInput = Pipe()
    process.standardError = FileHandle.nullDevice
    let output = Pipe()
    process.standardOutput = output
    output.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      // Only the latest line matters.
      guard let line = String(decoding: data, as: UTF8.self).split(separator: "\n").last else { return }
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
      let playing = fields[0] == "1"
      let app = fields.count > 1 && !fields[1].isEmpty ? String(fields[1]) : nil
      Task { @MainActor in self.update(playing, app: app) }
    }
    process.terminationHandler = { _ in
      output.fileHandleForReading.readabilityHandler = nil
      Task { @MainActor in
        self.process = nil
        self.update(nil, app: nil)
        // Started again a little later, in case it crashed.
        try? await Task.sleep(for: .seconds(10))
        self.start()
      }
    }
    do {
      try process.run()
      self.process = process
    } catch {}
  }

  private func update(_ playing: Bool?, app: String?) {
    guard playing != self.playing || app != self.app else { return }
    self.playing = playing
    self.app = app
    onChange?()
  }
}
