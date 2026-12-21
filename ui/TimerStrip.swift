import AppKit

final class TimerStrip: NSView {
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  private var time = ""
  private(set) var local = false
  private var fraction: CGFloat = 0
  func update(_ clock: Countdown, local: Bool) {
    guard !isHidden else { return }
    self.local = local
    time = local ? TimerPreferences.localTime() : clock.compactTime
    fraction = min(1, max(0, (clock.deadline?.timeIntervalSinceNow ?? clock.remaining) / Double(max(1, clock.duration))))
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    let text = NSAttributedString(string: time, attributes: [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
      .foregroundColor: local ? NSColor.white : mint
    ])
    text.draw(at: NSPoint(x: bounds.width - 31 - text.size().width,
                          y: round((bounds.height - (local ? 0 : 3) - text.size().height) / 2)))
    if local {
      let icon = NSImage(systemSymbolName: "clock", accessibilityDescription: "本機時間")?
        .withSymbolConfiguration(.init(paletteColors: [mint]))
      icon?.draw(in: NSRect(x: 50, y: round(bounds.midY - 8), width: 16, height: 16),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      return
    }
    var line = NSRect(x: 12, y: bounds.height - 2.5, width: bounds.width - 24, height: 1.5)
    mint.withAlphaComponent(0.18).setFill()
    NSBezierPath(roundedRect: line, xRadius: 0.75, yRadius: 0.75).fill()
    line.size.width *= fraction
    mint.withAlphaComponent(0.85).setFill()
    NSBezierPath(roundedRect: line, xRadius: 0.75, yRadius: 0.75).fill()
  }
}

extension Island {
  func updateCompactClock() {
    guard !timerStrip.isHidden else { return }
    timerStrip.update(countdown, local: showLocalClock)
    if timerStrip.local { return }
    let title = countdown.running ? "暫停倒數" : "繼續倒數"
    guard clockButton.toolTip != title else { return }
    clockButton.toolTip = title
    clockButton.setAccessibilityLabel(title)
    clockButton.contentTintColor = mint
    clockButton.image = NSImage(systemSymbolName: countdown.running ? "pause.fill" : "play.fill",
                                accessibilityDescription: title)?
      .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
  }

  @objc func toggleCompactClock() {
    guard !expanded, !toast, !clockButton.isHidden, countdown.active else { return }
    hoverTimer?.invalidate()
    if countdown.running {
      if countdown.seconds > 0 { countdown.pause() }
    } else {
      startClock()
    }
    refreshClock()
  }
}
