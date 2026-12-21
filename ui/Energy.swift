import AppKit
import IOKit.ps

extension Island {
  func startEnergyManagement() {
    let center = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
      center.addObserver(self, selector: #selector(screenOff), name: name, object: nil)
    }
    center.addObserver(self, selector: #selector(screenOn),
                       name: NSWorkspace.screensDidWakeNotification, object: nil)
    center.addObserver(self, selector: #selector(systemWoke),
                       name: NSWorkspace.didWakeNotification, object: nil)
    let source = IOPSNotificationCreateRunLoopSource({ _ in
      (NSApp.delegate as? Island)?.readPower()
    }, nil)?.takeRetainedValue()
    if let source = source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    readPower()
    startPolling()
  }

  func readPower() {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let kind = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return }
    let battery = kind as String == kIOPSBatteryPowerValue
    guard battery != onBattery else { return }
    onBattery = battery
    if pulse != nil { startPolling() }
  }

  func startPolling() {
    pulse?.invalidate()
    clipboardWatch?.invalidate()
    guard !screenSleeping else { return }
    let second = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 1)
    let timer = Timer(fire: second, interval: 1, repeats: true) { [weak self] _ in
      guard let self = self else { return }
      if self.onBattery && !self.expanded && self.skipCounters {
        self.refreshClock()
        self.skipCounters = false
      } else {
        self.tick()
        self.skipCounters = !self.expanded
      }
    }
    timer.tolerance = 0.025
    RunLoop.main.add(timer, forMode: .common)
    pulse = timer
    let watch = Timer(fire: second.addingTimeInterval(-0.5), interval: onBattery ? 0.5 : 0.25,
                      repeats: true) { [weak self] _ in self?.record(.general) }
    watch.tolerance = 0.04
    RunLoop.main.add(watch, forMode: .common)
    clipboardWatch = watch
  }

  @objc func screenOff() {
    guard !screenSleeping else { return }
    screenSleeping = true
    for timer in [pulse, clipboardWatch, mediaTimer, batteryTimer, passTimer, hoverTimer] {
      timer?.invalidate()
    }
    passTimer = nil
    metrics?.suspend()
    pets?.suspend()
  }

  @objc func systemWoke() {
    if CGDisplayIsAsleep(CGMainDisplayID()) == 0 { screenOn() }
  }

  @objc func screenOn() {
    guard screenSleeping else { return }
    screenSleeping = false
    startPolling()
    tick()
    position()
    passThrough()
    metrics?.resume()
    if let settings = pets?.settings, settings.window.isVisible {
      settings.update()
      settings.dex?.preview.animate(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    if mediaVisible { scan() }
    refreshPods()
  }
}
