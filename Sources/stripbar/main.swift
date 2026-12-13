import AppKit

// `stripbar --test <command>` hands a command to the running stripbar, for
// test-facetime.sh, and quits. See AppDelegate.listenForTests.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--test" {
  DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("local.stripbar.test"), object: CommandLine.arguments[2], userInfo: nil,
    deliverImmediately: true)
  exit(0)
}

// libmalloc's default allocator keeps a partly used page per size class and
// type, which here doubles the heap (17 MB dirty for 8 MB in use). Its
// space-efficient mode packs it. Even so, it spreads new blocks over every
// page it has, so the polling every 2 s dirties again, within minutes, the
// 4 MB that launch freed. The older allocator with one magazine reuses the
// same few pages. These are read from the environment only at launch, so
// start over once with them set, before AppKit is up. exec keeps the pid,
// so LaunchServices and the Accessibility grant see the same app.
if getenv("MallocSpaceEfficient") == nil, let path = Bundle.main.executablePath {
  setenv("MallocSpaceEfficient", "1", 1)
  setenv("MallocSecureAllocator", "0", 1)
  setenv("MallocMaxMagazines", "1", 1)
  execv(path, CommandLine.unsafeArgv)
}
// The allocator has read them by now. Left set, they pass to everything this
// app starts, and through Ghostty to every process in its terminals, where
// libmalloc prints "Maximum magazines set to 1" at each launch.
unsetenv("MallocSpaceEfficient")
unsetenv("MallocSecureAllocator")
unsetenv("MallocMaxMagazines")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
