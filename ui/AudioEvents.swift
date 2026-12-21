import AppKit
import CoreAudio

// Audio hardware changes are hints. They carry neither track metadata nor battery levels.
final class AudioEvents {
  let system = AudioObjectID(kAudioObjectSystemObject)
  private var device = AudioObjectID(0)
  private var hooks = [
    (AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)
  ]()
  private var running: AudioObjectPropertyListenerBlock?
  private var hardwareDelay: Timer?
  private var playbackDelay: Timer?
  var devicesChanged: () -> Void = {}
  var playbackChanged: () -> Void = {}
  var hookCount: Int { hooks.count + (running == nil ? 0 : 1) }
  private func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
  }
  private func scheduleHardware() {
    hardwareDelay?.invalidate()
    hardwareDelay = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: false) { [weak self] _ in
      self?.followOutput()
      self?.devicesChanged()
      self?.schedulePlayback()
    }
  }
  func schedulePlayback() {
    playbackDelay?.invalidate()
    playbackDelay = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
      self?.playbackChanged()
    }
  }
  func start() {
    for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
      var address = property(selector)
      let handler: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.scheduleHardware()
      }
      if AudioObjectAddPropertyListenerBlock(system, &address, .main, handler) == noErr {
        hooks.append((system, address, handler))
      }
    }
    followOutput()
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
    for event in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      center.addObserver(self, selector: #selector(appChanged(_:)), name: event, object: nil)
    }
  }
  @objc private func woke() { scheduleHardware() }
  @objc private func appChanged(_ n: Notification) {
    guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      let id = app.bundleIdentifier,
      playerIDs.contains(id)
    else { return }
    schedulePlayback()
  }
  private func followOutput() {
    var addr = property(kAudioHardwarePropertyDefaultOutputDevice)
    var current = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &current) == noErr else {
      return
    }
    if current == device && running != nil { return }
    detachOutput()
    guard current != 0 else { return }
    device = current
    var state = property(kAudioDevicePropertyDeviceIsRunningSomewhere)
    let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.schedulePlayback()
    }
    if AudioObjectAddPropertyListenerBlock(current, &state, .main, listener) == noErr {
      running = listener
    }
  }
  private func detachOutput() {
    var addr = property(kAudioDevicePropertyDeviceIsRunningSomewhere)
    if let running = running {
      AudioObjectRemovePropertyListenerBlock(device, &addr, .main, running)
    }
    running = nil
  }
  deinit {
    detachOutput()
    for (id, address, handler) in hooks {
      var a = address
      AudioObjectRemovePropertyListenerBlock(id, &a, .main, handler)
    }
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }
}
