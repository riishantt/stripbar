import AppKit
import Darwin

/// A coding-agent CLI that can show up in a Ghostty terminal.
struct Harness: Equatable, Sendable {
  let name: String
  /// Process names it runs under.
  let executables: Set<String>
  /// A path fragment of its script, for the ones that run under node or bun.
  let script: String?
  /// Text shown when there is no logo in Resources/logos named after it.
  let badge: String

  static let all = [
    Harness(name: "claude", executables: ["claude"], script: "@anthropic-ai/claude-code", badge: "C"),
    Harness(name: "codex", executables: ["codex"], script: "@openai/codex", badge: "Cx"),
    Harness(name: "agy", executables: ["agy", "antigravity"], script: nil, badge: "A"),
    Harness(name: "opencode", executables: ["opencode"], script: "opencode-ai", badge: "oc"),
    Harness(name: "kilo", executables: ["kilo"], script: "@kilocode", badge: "K"),
    Harness(name: "cline", executables: ["cline"], script: "/cline/", badge: "Cl"),
    Harness(name: "droid", executables: ["droid"], script: nil, badge: "D"),
    Harness(name: "gemini", executables: ["gemini"], script: "@google/gemini-cli", badge: "G"),
    Harness(name: "pi", executables: ["pi"], script: "pi-coding-agent", badge: "π"),
  ]

  /// The logo rounded to the bar's 22 points. The agent views are made anew
  /// each time one starts or stops working, so it is read and drawn once.
  @MainActor var logo: NSImage? {
    if let logo = Self.logos[name] { return logo }
    let logo = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "logos")
      .flatMap(NSImage.init(contentsOf:)).map { StripBar.rounded($0, side: 22) }
    Self.logos[name] = logo
    return logo
  }
  @MainActor private static var logos: [String: NSImage?] = [:]
}

struct Agent: Equatable, Sendable {
  let harness: Harness
  /// The terminal device it runs on, such as `ttys004`.
  let tty: String
  /// Working on an answer rather than waiting for you.
  var busy = false
}

/// Finds agent CLIs running in Ghostty terminals and focuses their terminal.
@MainActor
final class AgentWatcher {
  static let ghostty = "com.mitchellh.ghostty"

  var onChange: (() -> Void)?
  private(set) var agents: [Agent] = []
  /// Ghostty's terminal id for each tty, learned by `identify`.
  private var terminals: [String: String] = [:]
  private var identifying = false
  /// CPU time of each agent terminal's processes at the last poll.
  private var lastCPU: [String: (cpu: UInt64, at: Date)] = [:]

  func poll() {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghostty).first else {
      return update([])
    }
    var (found, cpu) = Self.scan(under: app.processIdentifier)
    let live = Set(found.map(\.tty))
    terminals = terminals.filter { live.contains($0.key) }
    // Only Claude's busy state comes from its title, and only once its
    // terminal is known, so Ghostty is asked only then.
    let needsTitles = found.contains { $0.harness.name == "claude" && terminals[$0.tty] != nil }
    let titles = !needsTitles ? [:] : Dictionary(
      (terminalTitles() ?? []).map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    let now = Date()
    for index in found.indices {
      let tty = found[index].tty
      let title = terminals[tty].flatMap { titles[$0] }
      found[index].busy = Self.isBusy(found[index].harness, title: title, cpu: cpu[tty] ?? 0, since: lastCPU[tty], now: now)
    }
    lastCPU = cpu.mapValues { ($0, now) }
    update(found)
    if let unknown = found.first(where: { terminals[$0.tty] == nil }) { identify(unknown.tty) }
  }

  /// Claude Code shows a spinning ◐◓◑◒ or braille dot at the start of the
  /// terminal title while it works and ✳ while it waits, which is exact.
  /// Other harnesses get no such signal, so for them (and for Claude until
  /// its terminal is known) busy means the terminal's processes used more
  /// than 3% of a core since the last poll; idle ones sit at 0.
  private static func isBusy(
    _ harness: Harness, title: String?, cpu: UInt64, since last: (cpu: UInt64, at: Date)?, now: Date
  ) -> Bool {
    if harness.name == "claude", let first = title?.unicodeScalars.first {
      return "◐◓◑◒".unicodeScalars.contains(first) || (0x2800...0x28FF).contains(first.value)
    }
    guard let last, cpu >= last.cpu else { return false }
    let seconds = now.timeIntervalSince(last.at)
    return seconds > 0 && Double(cpu - last.cpu) / 1e9 / seconds > 0.03
  }

  /// Brings the agent's terminal to the front.
  func focus(_ agent: Agent) {
    guard let id = terminals[agent.tty] else {
      NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghostty).first?.activate()
      return
    }
    let terminal = Self.specifier(of: "Gtrm", form: "ID  ", data: NSAppleEventDescriptor(string: id))
    let focused = Self.send("GhstFcus", to: terminal) != nil
    Self.send("miscactv", to: nil)
    // The terminal closed and the tty went to another one: learn it again.
    if !focused { terminals[agent.tty] = nil }
  }

  /// A new Ghostty tab in the folder, in the front window; a new window if
  /// none is open; or Ghostty itself, started there, if it is not running.
  func newTab(in folder: String) {
    guard FileManager.default.fileExists(atPath: folder) else { return NSSound.beep() }
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghostty).isEmpty else {
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.ghostty) else { return }
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.arguments = ["--working-directory=\(folder)"]
      NSWorkspace.shared.openApplication(at: url, configuration: configuration)
      return
    }
    // `with configuration {initial working directory: folder}`
    let surface = NSAppleEventDescriptor.record()
    surface.setDescriptor(NSAppleEventDescriptor(string: folder), forKeyword: Self.code("GScD"))
    // Ghostty opens the tab but answers `new tab` with error -1708, so its
    // reply cannot tell whether a window had to be made instead.
    let windows = Self.send("coregetd", to: Self.property("ID  ", of: Self.every("Gwnd")))
    if (windows?.numberOfItems ?? 0) > 0 {
      Self.send("GhstNTab", to: nil, with: ["GNtS": surface])
    } else {
      Self.send("GhstNWin", to: nil, with: ["GNwS": surface])
    }
    Self.send("miscactv", to: nil)
  }

  private func update(_ found: [Agent]) {
    guard found != agents else { return }
    agents = found
    onChange?()
  }

  // MARK: Which terminal a tty belongs to

  /// Ghostty's scripting gives each terminal an id and a title but not its
  /// tty. So the tty gets a marker title for a moment, the terminal now
  /// showing it is the one, and the old title goes back.
  private func identify(_ tty: String) {
    guard !identifying, let before = terminalTitles() else { return }
    let marker = "stripbar \(tty)"
    guard Self.setTitle(marker, on: tty) else { return }
    identifying = true
    Task {
      try? await Task.sleep(for: .milliseconds(200))
      identifying = false
      guard let after = terminalTitles(), let hit = after.first(where: { $0.title == marker }) else { return }
      terminals[tty] = hit.id
      Self.setTitle(before.first { $0.id == hit.id }?.title ?? "", on: tty)
    }
  }

  /// `get {id, name} of every terminal`, sent as two get-data events.
  private func terminalTitles() -> [(id: String, title: String)]? {
    let terminals = Self.every("Gtrm")
    guard let ids = Self.send("coregetd", to: Self.property("ID  ", of: terminals)),
      let titles = Self.send("coregetd", to: Self.property("pnam", of: terminals)),
      ids.numberOfItems == titles.numberOfItems
    else { return nil }
    guard ids.numberOfItems > 0 else { return [] }
    return (1...ids.numberOfItems).map {
      (ids.atIndex($0)?.stringValue ?? "", titles.atIndex($0)?.stringValue ?? "")
    }
  }

  // MARK: Apple Events

  // Raw Apple Events rather than NSAppleScript: compiling a script makes
  // macOS scan it with XProtect in this process, which keeps about 14 MB
  // of malware rules in memory for good.

  private static func code(_ text: String) -> FourCharCode {
    text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
  }

  /// An object specifier, such as `terminal id "…"` or `name of …`.
  private static func specifier(
    of kind: String, form: String, data: NSAppleEventDescriptor, in container: NSAppleEventDescriptor = .null()
  ) -> NSAppleEventDescriptor {
    let record = NSAppleEventDescriptor.record()
    record.setDescriptor(NSAppleEventDescriptor(typeCode: code(kind)), forKeyword: code("want"))
    record.setDescriptor(container, forKeyword: code("from"))
    record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
    record.setDescriptor(data, forKeyword: code("seld"))
    return record.coerce(toDescriptorType: code("obj ")) ?? record
  }

  /// `every terminal`, `every window`, …
  private static func every(_ kind: String) -> NSAppleEventDescriptor {
    var all = code("all ")
    return specifier(
      of: kind, form: "indx", data: NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &all, length: 4)!)
  }

  /// `id of …`, `name of …`
  private static func property(_ name: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
    specifier(of: "prop", form: "prop", data: NSAppleEventDescriptor(typeCode: code(name)), in: object)
  }

  /// Sends Ghostty an event, named by its class and id run together as in
  /// its scripting dictionary, and returns the result, or nil on an error.
  @discardableResult
  private static func send(
    _ event: String, to object: NSAppleEventDescriptor?, with parameters: [String: NSAppleEventDescriptor] = [:]
  ) -> NSAppleEventDescriptor? {
    let codes = Array(event.utf8)
    let message = NSAppleEventDescriptor(
      eventClass: code(String(decoding: codes[..<4], as: UTF8.self)),
      eventID: code(String(decoding: codes[4...], as: UTF8.self)),
      targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: ghostty),
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    if let object { message.setParam(object, forKeyword: code("----")) }
    for (keyword, value) in parameters { message.setParam(value, forKeyword: code(keyword)) }
    guard let reply = try? message.sendEvent(options: .waitForReply, timeout: 2),
      reply.paramDescriptor(forKeyword: code("errn")).map({ $0.int32Value == 0 }) ?? true
    else { return nil }
    return reply.paramDescriptor(forKeyword: code("----")) ?? .null()
  }

  /// Writes an OSC 2 title sequence to the terminal, as a program in it would.
  @discardableResult
  private static func setTitle(_ title: String, on tty: String) -> Bool {
    let fd = open("/dev/\(tty)", O_WRONLY | O_NOCTTY | O_NONBLOCK)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    let clean = String(String.UnicodeScalarView(title.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
    let bytes = Array("\u{1B}]2;\(clean)\u{07}".utf8)
    return write(fd, bytes, bytes.count) == bytes.count
  }

  // MARK: Process scan

  /// One agent per tty under Ghostty: the outermost harness process, so a
  /// harness's own helper processes do not count again. Also the total CPU
  /// time, in nanoseconds, of every process on each agent's tty, which
  /// includes the tools the agent runs.
  private static func scan(under ghostty: pid_t) -> (agents: [Agent], cpu: [String: UInt64]) {
    let processes = allProcesses()
    let parent = Dictionary(processes.map { ($0.pid, $0.ppid) }, uniquingKeysWith: { first, _ in first })
    var best: [String: (depth: Int, harness: Harness)] = [:]
    for process in processes {
      // Depth first: `harness` may read the process's arguments.
      guard let tty = process.tty, let depth = depth(of: process.pid, below: ghostty, parent: parent),
        let harness = harness(of: process)
      else { continue }
      if best[tty].map({ depth < $0.depth }) ?? true { best[tty] = (depth, harness) }
    }
    var cpu: [String: UInt64] = [:]
    for process in processes {
      guard let tty = process.tty, best[tty] != nil else { continue }
      cpu[tty, default: 0] += cpuTime(of: process.pid)
    }
    let agents = best.map { Agent(harness: $0.value.harness, tty: $0.key) }.sorted { $0.tty < $1.tty }
    return (agents, cpu)
  }

  private static let timebase: mach_timebase_info_data_t = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info
  }()

  /// User plus system time in nanoseconds. rusage reports it in mach time
  /// units, which differ from nanoseconds on Apple silicon.
  private static func cpuTime(of pid: pid_t) -> UInt64 {
    var info = rusage_info_v2()
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
    }
    guard status == 0 else { return 0 }
    return (info.ri_user_time + info.ri_system_time) * UInt64(timebase.numer) / UInt64(timebase.denom)
  }

  private static func depth(of pid: pid_t, below ancestor: pid_t, parent: [pid_t: pid_t]) -> Int? {
    var current = pid
    for depth in 0..<32 {
      guard let next = parent[current], next > 1 else { return nil }
      if next == ancestor { return depth }
      current = next
    }
    return nil
  }

  private static func harness(of process: RunningProcess) -> Harness? {
    if let match = Harness.all.first(where: { $0.executables.contains(process.name) }) { return match }
    // Some binaries are named otherwise (claude's is its version number), so
    // also go by the name the process was started as, argv[0].
    let arguments = Self.arguments(of: process.pid)
    let started = arguments.dropFirst().first.map { ($0 as NSString).lastPathComponent }
    if let started, let match = Harness.all.first(where: { $0.executables.contains(started) }) { return match }
    guard process.name == "node" || process.name == "bun" else { return nil }
    return Harness.all.first { harness in
      harness.script.map { script in arguments.contains { $0.contains(script) } } ?? false
    }
  }

  private struct RunningProcess {
    let pid: pid_t
    let ppid: pid_t
    let name: String
    let tty: String?
  }

  /// Names already looked up. devname reads every entry in /dev on each
  /// call, which was most of stripbar's CPU; a device number always names
  /// the same tty, so each is looked up once.
  private static var ttyNames: [dev_t: String] = [:]

  private static func ttyName(_ device: dev_t) -> String? {
    if let name = ttyNames[device] { return name }
    let name = devname(device, S_IFCHR).map { String(cString: $0) }
    ttyNames[device] = name
    return name
  }

  private static func allProcesses() -> [RunningProcess] {
    var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    var size = 0
    guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
    // Room for processes started between the two calls.
    var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
    size = list.count * MemoryLayout<kinfo_proc>.stride
    guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [] }
    return list.prefix(size / MemoryLayout<kinfo_proc>.stride).map { info in
      let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      let device = info.kp_eproc.e_tdev
      // -1 is NODEV: no controlling terminal.
      let tty = device == -1 ? nil : ttyName(device)
      return RunningProcess(pid: info.kp_proc.p_pid, ppid: info.kp_eproc.e_ppid, name: name, tty: tty)
    }
  }

  /// The executable path and arguments of a process of this user.
  private static func arguments(of pid: pid_t) -> [String] {
    var mib = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }
    let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
    // argc, then the executable path, NUL padding, then the arguments.
    let strings = buffer[4..<size].split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    return Array(strings.prefix(Int(argc) + 1))
  }
}
