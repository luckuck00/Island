import AppKit

extension Island {
  func animatePanel() {
    motion?.invalidate()
    let target = expanded ? 1.0 : 0.0
    let start = progress
    let begin = ProcessInfo.processInfo.systemUptime
    layout()
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      progress = target
      position()
      return
    }
    let timer = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] timer in
      guard let self = self else {
        timer.invalidate()
        return
      }
      let t = min(1, (ProcessInfo.processInfo.systemUptime - begin) / (self.expanded ? 0.26 : 0.18))
      self.progress = start + (target - start) * (1 - pow(1 - t, 3))
      self.position()
      if t >= 1 { timer.invalidate() }
    }
    motion = timer
    RunLoop.main.add(timer, forMode: .common)
  }
}
