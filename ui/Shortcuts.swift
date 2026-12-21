import AppKit

final class ShortcutMap {
  static let names = [
    "展開或收合", "剪貼簿", "計算機", "音樂來源", "系統監控", "計時器", "行事曆", "Island 設定", "藍牙設定", "上一首", "播放或暫停", "下一首",
    "切換到 AirPods",
  ]
  static let symbols = [
    "rectangle.compress.vertical", "clipboard", "plus.forwardslash.minus", "music.note.list",
    "waveform.path.ecg", "timer", "calendar", "gearshape", "airpodspro", "backward.fill",
    "playpause.fill", "forward.fill", "airplayaudio",
  ]
  static let standard: [UInt32] =
    [49, 9, 8, 46].map { UInt32($0) | 0x120000 } + Array(repeating: 0, count: 8) + [0x120000]
  static let flags: [(NSEvent.ModifierFlags, UInt32, String)] = [
    (.control, 4096, "⌃"), (.option, 2048, "⌥"), (.shift, 512, "⇧"), (.command, 256, "⌘"),
  ]
  static let labels: [UInt32: String] = [
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
    12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
    22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "−", 28: "8", 29: "0", 30: "]", 31: "O",
    32: "U", 33: "[", 34: "I", 35: "P", 36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
    42: "＼", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "⌫",
    65: "Num .", 67: "Num ×", 69: "Num +", 75: "Num ÷", 76: "Enter", 78: "Num −", 81: "Num =",
    82: "Num 0", 83: "Num 1", 84: "Num 2", 85: "Num 3", 86: "Num 4", 87: "Num 5", 88: "Num 6",
    89: "Num 7", 91: "Num 8", 92: "Num 9", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8",
    101: "F9", 103: "F11", 109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1", 123: "←",
    124: "→", 125: "↓", 126: "↑",
  ]
  static func chord(_ e: NSEvent) -> UInt32 {
    let mask = flags.reduce(UInt32(0)) { $0 | (e.modifierFlags.contains($1.0) ? $1.1 : 0) }
    return mask << 8 | UInt32(e.keyCode)
  }
  static func label(_ v: UInt32) -> String {
    if v == 0 { return "未設定" }
    return flags.filter { (v >> 8) & $0.1 != 0 }.map { $0.2 }.joined() + " "
      + (labels[v & 255] ?? "?")
  }
  let defaults: UserDefaults
  var values = standard
  var failed: Int32 = 0
  init(_ store: UserDefaults = .standard) {
    defaults = store
    if let saved = store.array(forKey: "globalKeys.v1") as? [NSNumber],
      saved.count == Self.names.count || saved.count == 12
    {
      var arr = saved.map { $0.uint32Value }
      if arr.count == 12 {
        let key = Self.standard[12]
        arr.append(arr.contains(key) ? 0 : key)
      }
      let used = arr.filter { $0 != 0 }
      if Set(used).count == used.count && used.allSatisfy(Self.valid) { values = arr }
    }
  }
  static func valid(_ chord: UInt32) -> Bool {
    labels[chord & 255] != nil && chord & 0x190000 != 0 && chord & ~0x1b00ff == 0
  }
  func install() -> Int32 {
    failed = configureShortcuts(values, UInt(values.count), true)
    return failed
  }
  func apply(_ next: [UInt32], reset: Bool = false) -> Bool {
    var active = next
    if !reset {
      for i in active.indices where next[i] == values[i] && failed & (1 << i) != 0 { active[i] = 0 }
    }
    guard configureShortcuts(active, UInt(active.count), false) == 0 else { return false }
    for i in next.indices where reset || next[i] != values[i] { failed &= ~(1 << i) }
    values = next
    defaults.set(next.map { NSNumber(value: $0) }, forKey: "globalKeys.v1")
    return true
  }
}

final class ShortcutPage: NSView {
  override var isFlipped: Bool { true }
  let map: ShortcutMap
  var recording: Int?
  var monitor: Any?
  let hint = NSTextField(labelWithString: "")
  var keys = [NSButton]()
  let help = "點按按鍵欄位後輸入組合鍵。按 Delete 清除，Esc 取消。"
  required init?(coder: NSCoder) { fatalError() }
  init(_ map: ShortcutMap) {
    self.map = map
    super.init(frame: NSRect(x: 0, y: 54, width: 694, height: 524))
    func label(
      _ s: String, _ x: Int, _ y: Int, _ w: Int, _ size: CGFloat = 13, _ bold: Bool = false
    ) {
      let f = NSTextField(labelWithString: s)
      f.frame = NSRect(x: x, y: y, width: w, height: Int(size) + 9)
      f.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
      addSubview(f)
    }
    func line(_ y: Int) {
      let v = NSBox(frame: NSRect(x: 32, y: y, width: 630, height: 1))
      v.boxType = .separator
      addSubview(v)
    }
    label("全域快捷鍵", 32, 20, 285, 20, true)
    let reset = NSButton(title: "恢復預設值…", target: self, action: #selector(resetAll))
    reset.frame = NSRect(x: 523, y: 15, width: 145, height: 33)
    addSubview(reset)
    hint.frame = NSRect(x: 32, y: 52, width: 632, height: 23)
    hint.font = .systemFont(ofSize: 13)
    addSubview(hint)
    line(83)
    for i in ShortcutMap.names.indices {
      let col = i < 6 || i == 12 ? 0 : 1
      let x = 32 + col * 330
      let y = 90 + (i == 12 ? 6 : i % 6) * 37
      let icon = NSImageView(frame: NSRect(x: x, y: y + 7, width: 19, height: 19))
      icon.image = NSImage(systemSymbolName: ShortcutMap.symbols[i], accessibilityDescription: nil)
      icon.contentTintColor = .secondaryLabelColor
      addSubview(icon)
      label(ShortcutMap.names[i], x + 27, y + 7, 116)
      let b = NSButton(title: "", target: self, action: #selector(start(_:)))
      b.frame = NSRect(x: x + 139, y: y, width: 162, height: 33)
      b.bezelStyle = .rounded
      b.tag = i
      keys.append(b)
      addSubview(b)
    }
    line(351)
    label("面板內操作", 32, 371, 200, 16, true)
    label("固定按鍵", 589, 373, 79, 12)
    for (i, pair) in [("選取上一筆或下一筆剪貼簿文字", "↑   ↓"), ("複製選取的文字並收合", "Return"), ("返回上一頁或收合面板", "Esc")]
      .enumerated()
    {
      label(pair.0, 32, 410 + i * 33, 440)
      let f = NSTextField(labelWithString: pair.1)
      f.font = .systemFont(ofSize: 13, weight: .medium)
      f.alignment = .right
      f.frame = NSRect(x: 500, y: 410 + i * 33, width: 154, height: 22)
      addSubview(f)
    }
    finish()
  }
  func finish(_ message: String? = nil, error: Bool = false) {
    if let monitor = monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    recording = nil
    hint.stringValue = message ?? (map.failed != 0 ? "標示警告的快捷鍵未能註冊，請改用其他按鍵。" : help)
    hint.textColor = error || map.failed != 0 ? .systemOrange : .secondaryLabelColor
    for (i, b) in keys.enumerated() {
      b.title = (map.failed & (1 << i) != 0 ? "⚠︎ " : "") + ShortcutMap.label(map.values[i])
      b.bezelColor = nil
      b.setAccessibilityLabel(ShortcutMap.names[i] + "，" + b.title)
    }
  }
  @objc func start(_ b: NSButton) {
    let was = recording
    finish()
    if was == b.tag { return }
    recording = b.tag
    b.title = "按下組合鍵…"
    b.setAccessibilityLabel(ShortcutMap.names[b.tag] + "，請按下組合鍵")
    b.bezelColor = .controlAccentColor
    hint.stringValue = "搭配 ⌃ Control、⌥ Option 或 ⌘ Command，亦可加上 ⇧ Shift。"
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self = self, self.recording != nil, self.window?.isKeyWindow == true else {
        return event
      }
      if event.isARepeat { return nil }
      if event.keyCode == 53 {
        self.finish()
        return nil
      }
      let value = ShortcutMap.chord(event)
      if value == 51 || value == 117 {
        self.capture(0)
      } else if ShortcutMap.valid(value) {
        self.capture(value)
      } else {
        self.hint.stringValue = "請搭配 Control、Option 或 Command，再按字母、數字或其他按鍵。"
      }
      return nil
    }
  }
  func capture(_ value: UInt32) {
    guard let i = recording else { return }
    if value != 0, let j = map.values.firstIndex(of: value), j != i {
      finish("這組快捷鍵已用於「" + ShortcutMap.names[j] + "」，請先清除或改用其他組合。", error: true)
      return
    }
    var next = map.values
    next[i] = value
    if next == map.values && map.failed & (1 << i) == 0 {
      finish()
      return
    }
    if next == map.values { map.failed &= ~(1 << i) }
    if map.apply(next) {
      finish()
    } else {
      if next == map.values { map.failed |= 1 << i }
      finish("這組快捷鍵無法註冊，請檢查系統或其他 App 的設定。原設定已保留。", error: true)
    }
  }
  @objc func resetAll() {
    finish()
    guard let window = window else { return }
    let a = NSAlert()
    a.messageText = "恢復預設快捷鍵？"
    a.informativeText = "還原五組預設快捷鍵，清除其餘自訂組合。"
    a.addButton(withTitle: "恢復預設值")
    a.addButton(withTitle: "取消")
    a.beginSheetModal(for: window) { [weak self] result in
      guard result == .alertFirstButtonReturn, let self = self else { return }
      if self.map.apply(ShortcutMap.standard, reset: true) {
        self.finish()
      } else {
        self.finish("預設按鍵已被占用，原設定已保留。", error: true)
      }
    }
  }
}
