import Foundation

/// A running log of what the bar decides during calls, kept so a glitch
/// can be traced afterwards: ~/Library/Logs/stripbar/stripbar.log. It
/// starts over once it passes 1 MB, keeping the last one as .old.log.
@MainActor
enum Log {
  static let url = URL.libraryDirectory.appending(path: "Logs/stripbar/stripbar.log")
  private static var handle: FileHandle?
  private static let formatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return formatter
  }()

  static func write(_ line: String) {
    if handle == nil { open() }
    guard let handle else { return }
    handle.write(Data("\(formatter.string(from: Date())) \(line)\n".utf8))
    if handle.offsetInFile > 1_000_000 {
      try? handle.close()
      self.handle = nil
      let old = url.deletingPathExtension().appendingPathExtension("old.log")
      try? FileManager.default.removeItem(at: old)
      try? FileManager.default.moveItem(at: url, to: old)
    }
  }

  private static func open() {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: url.path) {
      FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    handle = try? FileHandle(forWritingTo: url)
    handle?.seekToEndOfFile()
  }
}
