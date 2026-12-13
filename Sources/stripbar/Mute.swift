import CoreAudio

/// Whether the default output device is muted, however it was muted: the
/// bar, the keyboard, or the menu bar. CoreAudio reports each change, and
/// a switch to another device (headphones, a display), so nothing polls.
@MainActor
final class MuteWatcher {
  var onChange: (() -> Void)?
  private(set) var muted = false
  private var device = AudioObjectID(kAudioObjectUnknown)
  private var listener: AudioObjectPropertyListenerBlock?

  init() {
    var defaultOutput = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultOutput, .main) { [weak self] _, _ in
      MainActor.assumeIsolated { self?.follow() }
    }
    follow()
  }

  /// Moves the mute listener to the current default output device.
  private func follow() {
    var defaultOutput = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
    var current = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultOutput, 0, nil, &size, &current)
    if current != device {
      var mute = Self.address(kAudioDevicePropertyMute)
      if let listener { AudioObjectRemovePropertyListenerBlock(device, &mute, .main, listener) }
      device = current
      let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.read() }
      }
      listener = AudioObjectAddPropertyListenerBlock(device, &mute, .main, block) == noErr ? block : nil
    }
    read()
  }

  private func read() {
    var mute = Self.address(kAudioDevicePropertyMute)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    // A device without a mute control (some displays) is never muted.
    let now = AudioObjectHasProperty(device, &mute)
      && AudioObjectGetPropertyData(device, &mute, 0, nil, &size, &value) == noErr && value != 0
    guard now != muted else { return }
    muted = now
    onChange?()
  }

  private static func address(
    _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }
}
