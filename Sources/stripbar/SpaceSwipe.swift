import CoreGraphics
import Foundation

/// A synthetic Dock swipe: the event a trackpad swipe between Spaces turns
/// into. The Dock shows the Space beside this one at once, skipping the
/// slide Ctrl-arrow plays. Worked out from Tinycast's Instant Space
/// Switcher; every field and constant below is undocumented.
enum SpaceSwipe {
  /// macOS 27 checks a swipe against the IOHID data it carries, which
  /// earlier systems neither need nor send. The running OS decides, so this
  /// cannot be `#available`.
  static let augmented = ProcessInfo.processInfo.isOperatingSystemAtLeast(
    OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))

  /// macOS 27 coalesces phases posted back to back, which lands as a
  /// double move, so each phase and each swipe waits this long.
  static let phaseDelay = Duration.milliseconds(10)

  private enum Phase: Int64, CaseIterable {
    case began = 1, changed = 2, ended = 4
  }

  /// Posts one whole swipe: began, changed, ended. The Dock ignores a swipe
  /// missing a phase. `right` shows the Space to the right.
  @MainActor static func post(right: Bool) async {
    // macOS 27 applies Natural Scrolling to a synthetic swipe; undo it.
    // The key is absent until first changed, and macOS defaults it on.
    let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
    let sign: Double = (right != (augmented && natural)) ? 1 : -1
    for phase in Phase.allCases {
      guard let event = event(phase, sign: sign) else { return }
      event.post(tap: .cgSessionEventTap)
      if augmented, phase != .ended { try? await Task.sleep(for: phaseDelay) }
    }
  }

  /// Momentum, not speed: 2000 overshoots by two Spaces.
  private static let velocity = 1000.0
  private static let positionX = 0.1

  private static func event(_ phase: Phase, sign: Double) -> CGEvent? {
    guard let event = CGEvent(source: nil) else { return nil }
    // A fresh event has no timestamp, and the payload needs one.
    let timestamp = mach_absolute_time()
    // leastNonzeroMagnitude survives the old path but is 0 in 16.16 fixed point.
    let progress = sign * (augmented ? 0.000016 : Double(Float.leastNonzeroMagnitude))
    func set(_ field: UInt32, _ value: Int64) {
      CGEventField(rawValue: field).map { event.setIntegerValueField($0, value: value) }
    }
    func set(_ field: UInt32, _ value: Double) {
      CGEventField(rawValue: field).map { event.setDoubleValueField($0, value: value) }
    }
    set(55, Int64(30))  // event type: Dock control
    set(110, Int64(23))  // HID type: Dock swipe
    set(132, phase.rawValue)
    set(124, progress)
    set(123, Int64(1))  // horizontal
    guard augmented else {
      set(129, sign * velocity)
      set(130, sign * velocity)
      return event
    }
    set(134, phase.rawValue)  // phase again
    set(138, 3.0)  // zoom delta y
    set(169, Double(timestamp))
    set(125, positionX)
    // Velocity before the last phase makes the Space slide back.
    if phase == .ended { set(129, sign * velocity) }
    return splice(event, payload: payload(phase, progress: progress, sign: sign, timestamp: timestamp))
  }

  /// No setter reaches field 4205, so the payload is appended to the
  /// serialized event, framed as `CGEventCreateData` frames a field: a
  /// big-endian size, then the field number. Only data version 2 is known.
  private static func splice(_ event: CGEvent, payload: Data) -> CGEvent? {
    guard var bytes = event.__data(allocator: nil) as Data?, bytes.starts(with: [0, 0, 0, 2]) else { return nil }
    let field = 4205
    bytes.append(contentsOf: [payload.count >> 8, payload.count, field >> 8, field].map { UInt8(truncatingIfNeeded: $0) })
    bytes.append(payload)
    return CGEvent(withDataAllocator: nil, data: bytes as CFData)
  }

  /// The IOHID queue element macOS 27 checks the swipe against: a header,
  /// a fluid touch gesture record, and on the last phase a velocity record.
  /// Packed little-endian.
  private static func payload(_ phase: Phase, progress: Double, sign: Double, timestamp: UInt64) -> Data {
    let last = phase == .ended
    var data = Data()
    func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    func fixed(_ value: Double) -> Int32 {
      let fixed = Int32(value * 65536)
      return fixed == 0 && value != 0 ? (value > 0 ? 1 : -1) : fixed
    }
    /// IOHIDEventBase: size, type, options, depth, three reserved bytes.
    func base(size: UInt32, type: UInt32, options: UInt32, depth: UInt8) {
      put(size); put(type); put(options); put(depth)
      data.append(contentsOf: [0, 0, 0])
    }
    // IOHIDSystemQueueElementHeader: timestamp, sender, options, attribute length, count.
    put(timestamp); put(UInt64(0)); put(UInt32(0)); put(UInt32(0)); put(UInt32(last ? 2 : 1))
    // IOHIDFluidTouchGestureData: position x/y/z, swipe mask, motion, flavour (Dock primary), progress.
    base(size: 40, type: 23, options: UInt32(phase.rawValue & 0xFF) << 24, depth: 0)
    put(fixed(positionX)); put(Int32(0)); put(Int32(0)); put(UInt32(0))
    put(UInt16(1)); put(UInt16(3)); put(fixed(progress))
    if last {
      // IOHIDVelocityEventData: x/y/z.
      base(size: 28, type: 9, options: 0, depth: 1)
      put(fixed(sign * velocity)); put(Int32(0)); put(Int32(0))
    }
    return data
  }
}
