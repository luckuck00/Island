import AppKit

struct TimerPreferences {
  let defaults: UserDefaults
  static let initial = [60, 300, 600, 3600]
  var values: [Int] {
    get {
      guard let v = defaults.array(forKey: "timer.presets") as? [Int],
            v.count == 4, v.allSatisfy({ (1...359999).contains($0) }) else { return Self.initial }
      return v
    }
    nonmutating set { defaults.set(newValue, forKey: "timer.presets") }
  }
  var showClock: Bool {
    get { defaults.bool(forKey: "timer.compactClock") }
    nonmutating set { defaults.set(newValue, forKey: "timer.compactClock") }
  }
  static func parse(_ text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.count <= 4 && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
    let v = parts.compactMap { Int($0) }
    guard v.count == parts.count, v.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
    let seconds = v.count == 1 ? v[0] * 60 : v.reduce(0) { $0 * 60 + $1 }
    return (1...359999).contains(seconds) ? seconds : nil
  }
  static func digits(_ n: Int) -> String {
    String(format: "%02d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
  }
  static func title(_ n: Int) -> String {
    if n % 3600 == 0 { return "\(n / 3600) 小時" }
    if n % 60 == 0 && n < 3600 { return "\(n / 60) 分" }
    if n < 60 { return "\(n) 秒" }
    return n < 3600 ? String(digits(n).suffix(5)) : digits(n)
  }
  static func localTime(_ date: Date = Date()) -> String {
    let c = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .second], from: date)
    return String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
  }
}

extension Island {
  private static let fallbackTimerDefaults: UserDefaults = {
    if CommandLine.arguments.contains("--time-test") {
      return UserDefaults(suiteName: UUID().uuidString)!
    }
    return .standard
  }()
  var timerPrefs: TimerPreferences { TimerPreferences(defaults: pets?.defaults ?? Self.fallbackTimerDefaults) }
  var showLocalClock: Bool { !countdown.active && timerPrefs.showClock }
  func applyPresets(_ values: [Int]) {
    let old = timerPrefs.values
    timerPrefs.values = values
    if !countdown.running && countdown.remaining == Double(countdown.duration),
       let index = old.lastIndex(of: countdown.duration) {
      countdown.set(values[index])
    }
    if tools?.timerMode == true { tools?.renderTimer() }
  }
}

final class PresetEditor: NSObject, NSTextFieldDelegate {
  weak var host: Island?
  let fields = (0..<4).map { _ in NSTextField() }
  let hint = NSTextField(labelWithString: "")
  let clock = NSSwitch()
  let help = "輸入分鐘、分:秒或時:分:秒，按 Return 儲存。"
  func install(_ page: NSView, _ owner: Island) {
    host = owner
    for (i, field) in fields.enumerated() {
      let x = 45 + CGFloat(i) * 155
      let title = NSTextField(labelWithString: "預設 \(i + 1)")
      title.frame = NSRect(x: x, y: 82, width: 136, height: 20)
      title.font = .systemFont(ofSize: 12, weight: .medium)
      title.textColor = .secondaryLabelColor
      page.addSubview(title)
      field.frame = NSRect(x: x, y: 105, width: 138, height: 28)
      field.font = .monospacedDigitSystemFont(ofSize: 16, weight: .medium)
      field.alignment = .center
      field.bezelStyle = .roundedBezel
      field.setAccessibilityLabel(title.stringValue + "，時分秒")
      field.delegate = self
      field.tag = i
      page.addSubview(field)
    }
    hint.frame = NSRect(x: 45, y: 142, width: 600, height: 20)
    hint.font = .systemFont(ofSize: 12)
    page.addSubview(hint)
    let restore = NSButton(title: "還原預設時間", target: self, action: #selector(reset))
    restore.frame = NSRect(x: 521, y: 21, width: 135, height: 32)
    page.addSubview(restore)
    clock.frame = NSRect(x: 605, y: 201, width: 42, height: 26)
    clock.setAccessibilityLabel("收合時顯示本機時間")
    clock.target = self
    clock.action = #selector(toggleClock)
    page.addSubview(clock)
    reload()
  }
  func reload() {
    guard let prefs = host?.timerPrefs else { return }
    for (field, n) in zip(fields, prefs.values) { field.stringValue = TimerPreferences.digits(n) }
    clock.state = prefs.showClock ? .on : .off
    hint.stringValue = help
    hint.textColor = .secondaryLabelColor
  }
  @objc func toggleClock() {
    guard let host = host else { return }
    host.timerPrefs.showClock = clock.state == .on
    host.position()
  }
  @objc func reset() {
    hint.window?.makeFirstResponder(nil)
    host?.applyPresets(TimerPreferences.initial)
    reload()
  }
  func controlTextDidEndEditing(_ note: Notification) {
    guard let field = note.object as? NSTextField, let host = host else { return }
    var values = host.timerPrefs.values
    guard let n = TimerPreferences.parse(field.stringValue) else {
      field.stringValue = TimerPreferences.digits(values[field.tag])
      hint.stringValue = "預設 \(field.tag + 1) 已保留原值。請輸入 00:00:01 到 99:59:59 之間的時間。"
      hint.textColor = .systemOrange
      return
    }
    values[field.tag] = n
    host.applyPresets(values)
    field.stringValue = TimerPreferences.digits(n)
    hint.stringValue = help
    hint.textColor = .secondaryLabelColor
  }
}
