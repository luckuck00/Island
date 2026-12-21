import AppKit

final class Gauge: NSView {
  let image: NSImageView
  let color: NSColor
  var fraction = 0.0 {
    didSet {
      if (oldValue * 200).rounded() != (fraction * 200).rounded() { needsDisplay = true }
    }
  }
  init(_ symbol: String, _ ink: NSColor) {
    color = ink
    image = NSImageView()
    image.image =
      NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "circle.fill", accessibilityDescription: symbol)
    super.init(frame: .zero)
    image.contentTintColor = ink
    image.imageScaling = .scaleProportionallyUpOrDown
    image.frame = NSRect(x: 5, y: 5, width: 12, height: 12)
    addSubview(image)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
    p.lineWidth = 1.5
    color.withAlphaComponent(0.25).setStroke()
    p.stroke()
    guard fraction > 0 else { return }
    let arc = NSBezierPath()
    arc.appendArc(
      withCenter: NSPoint(x: 11, y: 11), radius: 10, startAngle: 90, endAngle: 90 - fraction * 360,
      clockwise: true)
    arc.lineWidth = 1.6
    arc.lineCapStyle = .round
    color.setStroke()
    arc.stroke()
  }
}
final class Flipped: NSView { override var isFlipped: Bool { true } }
struct Pods: Equatable, Decodable {
  let name: String
  let levels: [String]
  var summary: String { levels.isEmpty ? "已連線 · 電量暫無資料" : levels.joined(separator: "   ") }
  enum ProbeError: Error { case failed }
  static func read() throws -> Pods? {
    guard let ptr = read_pods() else { throw ProbeError.failed }
    defer { release_script(ptr) }
    return try JSONDecoder().decode(Pods?.self, from: Data(bytes: ptr, count: strlen(ptr)))
  }
}

// Post one press and release, as on a Mac keyboard. The OS chooses the active player.
func mediaKey(_ action: Int) -> Bool {
  let key = [1: 16, 2: 17, 3: 18][action]!
  for state in [0xA, 0xB] {
    guard
      let event = NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, subtype: 8,
        data1: (key << 16) | (state << 8), data2: -1)?.cgEvent
    else { return false }
    event.post(tap: .cghidEventTap)
  }
  return true
}

// Execute scripts outside the AppKit event loop. Separate queues keep scans off the control path.
func musicCommand(_ t: Track, _ action: Int) -> String? {
  guard
    let ptr = player_command(Int32(t.app), Int32(t.win), Int32(t.tab), Int32(action), t.identity)
  else { return nil }
  defer { release_script(ptr) }
  return String(cString: ptr).trimmingCharacters(in: .newlines)
}
func mediaSnapshot(_ active: [Int]) -> ([Track], [String]) {
  var list = [Track]()
  var errors = [String]()
  for i in active {
    guard let text = musicCommand(Track(app: i, win: 0, tab: 0, title: ""), 5) else {
      errors.append(apps[i] + " · 檢查自動化權限")
      continue
    }
    for line in text.split(separator: "\n") {
      let f = line.split(separator: "\t", maxSplits: 3)
      guard f.count == 4, let win = Int(f[0]), let tab = Int(f[1]) else { continue }
      let token = f[2].split(separator: ":", maxSplits: 1)
      guard let status = token.first else { continue }
      list.append(
        Track(
          app: i, win: win, tab: tab, title: String(f[3]), state: String(status),
          identity: token.count > 1 ? UInt32(token[1]) ?? 0 : 0))
    }
  }
  return (list, errors)
}
