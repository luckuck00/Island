import AppKit
import EventKit

struct TimerAlerts {
  let defaults: UserDefaults
  var sound: Bool {
    get { defaults.object(forKey: "timer.sound") as? Bool ?? true }
    nonmutating set { defaults.set(newValue, forKey: "timer.sound") }
  }
  var banner: Bool {
    get { defaults.object(forKey: "timer.banner") as? Bool ?? true }
    nonmutating set { defaults.set(newValue, forKey: "timer.banner") }
  }
}

final class Countdown {
  var playSound: () -> Void = { NSSound.beep() }
  var duration = 3600
  var remaining: TimeInterval = 3600
  var deadline: Date?
  var alarm: Timer?
  var running: Bool { deadline != nil }
  var seconds: Int { max(0, Int(ceil(deadline?.timeIntervalSinceNow ?? remaining))) }
  var label: String {
    let n = seconds
    return String(format: "%02d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
  }
  var active: Bool { running || (remaining > 0 && remaining < Double(duration)) }
  var stripWidth: CGFloat { active ? (duration >= 3600 ? 60 : 42) : 0 }
  var compactTime: String { duration >= 3600 ? label : String(label.suffix(5)) }
  func set(_ n: Int) {
    alarm?.invalidate()
    alarm = nil
    deadline = nil
    duration = min(359999, max(0, n))
    remaining = Double(duration)
  }
  func pause() {
    guard let end = deadline else { return }
    remaining = max(0, end.timeIntervalSinceNow)
    alarm?.invalidate()
    alarm = nil
    deadline = nil
  }
}
extension Island {
  @objc func openCalendar() { openTime(false) }
  @objc func openTimer() { openTime(true) }
  func openTime(_ timer: Bool) {
    guard expanded else { return }
    hoverTimer?.invalidate()
    hoverOpened = false
    mediaTimer?.invalidate()
    tools = TimePage(self, timer)
    layout()
    panel.makeKeyAndOrderFront(nil)
  }
  func updateTimerIcon() {
    let c = countdown
    timerIcon?.contentTintColor =
      c.running ? mint : (c.remaining == 0 && c.duration > 0 ? lilac : .white)
    timerIcon?.toolTip = c.running ? "倒數 " + c.label : "計時器"
  }
  func startClock() {
    let c = countdown
    guard !c.running, c.duration > 0 else { return }
    if c.remaining <= 0 { c.remaining = Double(c.duration) }
    let end = Date().addingTimeInterval(c.remaining)
    c.deadline = end
    let alarm = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
      self?.refreshClock()
    }
    c.alarm = alarm
    RunLoop.main.add(alarm, forMode: .common)
  }
  func refreshClock() {
    defer {
      if !expanded && !toast && progress == 0 {
        let visible = countdown.active || showLocalClock
        if timerStrip.isHidden == visible || (visible && timerStrip.local != showLocalClock) { position() }
        else if visible { updateCompactClock() }
      }
    }
    if countdown.running && countdown.seconds == 0 {
      countdown.pause()
      if tools?.timerMode == true { tools?.renderTimer() }
      let alerts = TimerAlerts(defaults: timerPrefs.defaults)
      if alerts.sound { countdown.playSound() }
      if !alerts.banner {
        updateTimerIcon()
        return
      }
      if !expanded {
        toastTimer?.invalidate()
        timerToast = true
        toast = true
        layout()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
          guard let self = self, self.timerToast else { return }
          self.timerToast = false
          self.toast = false
          self.layout()
        }
      } else if tools?.timerMode != true {
        showTimeBanner()
      }
    }
    updateTimerIcon()
    tools?.updateDigits()
  }
  func showTimeBanner(_ title:String = "計時結束") {
    let notice = NSTextField(labelWithString: title)
    notice.frame = NSRect(x: 36, y: 1, width: body.bounds.width - 72, height: 25)
    notice.alignment = .center
    notice.drawsBackground = true
    notice.backgroundColor = .black
    notice.textColor = mint
    notice.font = .systemFont(ofSize: 15, weight: .semibold)
    body.addSubview(notice)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak notice] in
      notice?.removeFromSuperview()
    }
  }
}

final class TimePage: NSView {
  override var isFlipped: Bool { true }
  unowned let host: Island
  let timerMode: Bool
  var c: Countdown { host.countdown }
  var w: CGFloat { bounds.width }
  var digits = [NSTextField]()
  var stamp: NSTextField?
  var localTime: NSTextField?
  var selected = Date()
  var dayMode = false
  let calendar = Calendar(identifier: .gregorian)
  static let queue = DispatchQueue(label: "island.calendar", qos: .userInitiated)
  static let store = EKEventStore()
  var requestID = 0
  required init?(coder: NSCoder) { fatalError() }
  init(_ owner: Island, _ timer: Bool) {
    host = owner
    timerMode = timer
    super.init(frame: NSRect(x: 0, y: 0, width: owner.body.bounds.width, height: 198))
    if timer { renderTimer() } else { month() }
  }
  @discardableResult func text(
    _ s: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat = 13,
    _ color: NSColor = .white
  ) -> NSTextField {
    let f = NSTextField(labelWithString: s)
    f.font = .monospacedDigitSystemFont(ofSize: size, weight: .medium)
    f.textColor = color
    f.alignment = .center
    f.frame = NSRect(x: x, y: y, width: width, height: ceil(size * 1.45) + 2)
    f.lineBreakMode = .byTruncatingTail
    f.maximumNumberOfLines = 1
    addSubview(f)
    return f
  }
  @discardableResult func key(
    _ s: String, _ symbol: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
    _ action: Selector, _ color: NSColor = .white, _ fill: Bool = false
  ) -> NSButton {
    let b = NSButton(frame: NSRect(x: x, y: y, width: width, height: height))
    b.isBordered = false
    b.target = self
    b.action = action
    b.title = ""
    b.setAccessibilityLabel(s)
    if symbol.isEmpty {
      b.attributedTitle = NSAttributedString(
        string: s,
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: height < 24 ? 12 : 13, weight: .semibold),
          .foregroundColor: color,
        ])
    } else {
      b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: s)
      b.imagePosition = .imageOnly
      b.contentTintColor = color
      b.toolTip = s
    }
    if fill {
      b.wantsLayer = true
      b.layer?.backgroundColor = color.withAlphaComponent(0.17).cgColor
      b.layer?.cornerRadius = min(10, height / 2)
    }
    addSubview(b)
    return b
  }
  func header() {
    requestID += 1
    subviews.forEach { $0.removeFromSuperview() }
    key("返回", "chevron.left", 8, 0, 36, 28, #selector(goBack))
  }
  @objc func goBack() {
    if dayMode {
      month()
      return
    }
    host.tools = nil
    host.layout()
    host.scheduleMedia()
  }
  func renderTimer() {
    header()
    digits.removeAll()
    let editing = !c.running && c.remaining == Double(c.duration)
    stamp = text("", 46, 4, 100, 14)
    stamp?.alignment = .left
    localTime = text("", w - 193, 6, 137, 12, .lightGray)
    localTime?.alignment = .right
    key("重設", "arrow.counterclockwise", w - 50, 0, 40, 28, #selector(reset))
    let mid = w / 2
    for i in 0..<3 {
      let x = mid + CGFloat(i - 1) * 79 - 34
      if editing {
        for direction in [-1, 1] {
          let b = key(
            (direction > 0 ? "增加" : "減少") + ["小時", "分鐘", "秒"][i],
            direction > 0 ? "chevron.up" : "chevron.down", x, direction > 0 ? 29 : 99, 68, 23,
            #selector(adjust(_:)), .lightGray)
          b.tag = direction * [3600, 60, 1][i]
          b.setButtonType(.momentaryChange)
          b.isContinuous = true
          b.setPeriodicDelay(0.42, interval: 0.09)
        }
      }
      digits.append(text("", x, editing ? 50 : 53, 68, 40, mint))
      if i < 2 { text(":", x + 63, editing ? 50 : 53, 21, 37, .lightGray) }
    }
    if editing {
      for (i, n) in host.timerPrefs.values.enumerated() {
        let b = key(
          TimerPreferences.title(n), "", mid - 164 + CGFloat(i) * 83, 125, 79, 25, #selector(preset(_:)),
          c.duration == n ? mint : .lightGray, c.duration == n)
        b.tag = n
      }
    } else {
      let bar = NSProgressIndicator(frame: NSRect(x: 44, y: 119, width: w - 88, height: 6))
      bar.isIndeterminate = false
      bar.minValue = 0
      bar.maxValue = Double(c.duration)
      bar.doubleValue = Double(c.seconds)
      addSubview(bar)
    }
    let title = c.running ? "暫停" : (editing ? "開始" : c.remaining == 0 ? "再計時一次" : "繼續")
    key(title, "", mid - 72, 155, 144, 32, #selector(runClock), c.running ? lilac : mint, true)
      .isEnabled = c.duration > 0
    updateDigits()
  }
  func updateDigits() {
    guard timerMode else { return }
    localTime?.stringValue = "本機時間  " + TimerPreferences.localTime()
    let done = !c.running && c.remaining == 0 && c.duration > 0
    stamp?.stringValue =
      done ? "計時結束" : c.running ? "倒數中" : c.remaining != Double(c.duration) ? "已暫停" : "計時器"
    let parts = c.label.components(separatedBy: ":")
    for (i, f) in digits.enumerated() { f.stringValue = parts[i] }
    (subviews.first { $0 is NSProgressIndicator } as? NSProgressIndicator)?.doubleValue = Double(
      c.seconds)
  }
  @objc func adjust(_ b: NSButton) {
    let unit = abs(b.tag)
    let cap = unit == 3600 ? 100 : 60
    let n = c.duration / unit % cap
    c.set(c.duration + (((n + (b.tag > 0 ? 1 : -1) + cap) % cap) - n) * unit)
    updateDigits()
    for case let item as NSButton in subviews {
      if item.attributedTitle.string == "開始" { item.isEnabled = c.duration > 0 }
      if item.action == #selector(preset(_:)) {
        let color: NSColor = item.tag == c.duration ? mint : .lightGray
        item.wantsLayer = true
        item.layer?.cornerRadius = 10
        item.layer?.backgroundColor =
          item.tag == c.duration ? mint.withAlphaComponent(0.17).cgColor : nil
        item.attributedTitle = NSAttributedString(
          string: item.attributedTitle.string,
          attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: color,
          ])
      }
    }
  }
  @objc func preset(_ b: NSButton) {
    c.set(b.tag)
    renderTimer()
  }
  @objc func reset() {
    c.set(c.duration)
    renderTimer()
  }
  @objc func runClock() {
    if c.running { c.pause() } else { host.startClock() }
    renderTimer()
  }
  var first: Date { calendar.dateInterval(of: .month, for: selected)!.start }
  func month() {
    dayMode = false
    header()
    let title =
      "\(calendar.component(.year,from:selected)) 年 \(calendar.component(.month,from:selected)) 月"
    text(title, 43, 4, 123, 14).alignment = .left
    key("上個月", "chevron.left", w - 153, 0, 33, 28, #selector(moveMonth(_:))).tag = -1
    key("今天", "", w - 120, 0, 49, 28, #selector(today), mint)
    key("下個月", "chevron.right", w - 71, 0, 32, 28, #selector(moveMonth(_:))).tag = 1
    key("開啟行事曆 App", "arrow.up.right.square", w - 40, 0, 32, 28, #selector(launch))
    let col = (w - 28) / 7
    let start = (host.pets?.defaults ?? .standard).bool(forKey: "calendar.mondayFirst") ? 1 : 0
    let offset = (calendar.component(.weekday, from: first) - 1 - start + 7) % 7
    let count = calendar.range(of: .day, in: .month, for: first)!.count
    let height: CGFloat = offset + count > 35 ? 23 : 27
    let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
    for i in 0..<7 {
      let day = (i + start) % 7
      text(
        weekdays[day], 14 + CGFloat(i) * col, 31, col, 11, day == 0 || day == 6 ? lilac : .lightGray
      )
    }
    for day in 1...count {
      let pos = day - 1 + offset
      let d = calendar.date(byAdding: .day, value: day - 1, to: first)!
      let now = calendar.isDateInToday(d)
      let chosen = calendar.isDate(d, inSameDayAs: selected)
      let color: NSColor = now ? mint : chosen ? lilac : .white
      let b = key(
        String(day), "", 14 + CGFloat(pos % 7) * col + 4, 49 + CGFloat(pos / 7) * height, col - 8,
        height - 1, #selector(chooseDay(_:)), color, now || chosen)
      b.setAccessibilityLabel(title + " \(day) 日")
      b.tag = day
    }
  }
  @objc func today() {
    selected = Date()
    month()
  }
  @objc func moveMonth(_ b: NSButton) {
    guard let date = calendar.date(byAdding: .month, value: b.tag, to: first) else { return }
    selected = date
    month()
  }
  @objc func launch() {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
      host.toggle()
      NSWorkspace.shared.open(url)
    }
  }
  @objc func chooseDay(_ b: NSButton) {
    selected = calendar.date(byAdding: .day, value: b.tag - 1, to: first)!
    agenda()
  }
  static var allowed: Bool {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(macOS 14, *) { return status == .fullAccess }
    return status == .authorized
  }
  @objc func connect() {
    Self.manageAccess { [weak self] in
      if let self = self, self.dayMode { self.agenda() }
    }
  }
  static func manageAccess(_ done: @escaping () -> Void) {
    let status = EKEventStore.authorizationStatus(for: .event)
    if allowed || status == .denied || status == .restricted {
      NSWorkspace.shared.open(
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
      return
    }
    let completion: EKEventStoreRequestAccessCompletionHandler = { _, _ in
      DispatchQueue.main.async { done() }
    }
    if #available(macOS 14, *) {
      Self.store.requestFullAccessToEvents(completion: completion)
    } else {
      Self.store.requestAccess(to: .event, completion: completion)
    }
  }
  @objc func moveDay(_ b: NSButton) {
    if let next = calendar.date(byAdding: .day, value: b.tag, to: selected) {
      selected = next
      agenda()
    }
  }
  func agenda() {
    dayMode = true
    header()
    let interval = calendar.dateInterval(of: .day, for: selected)!
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "zh_TW")
    fmt.dateFormat = "M 月 d 日 EEEE"
    text(fmt.string(from: selected), 43, 4, 170, 14).alignment = .left
    key("前一天", "chevron.left", w - 119, 0, 36, 28, #selector(moveDay(_:))).tag = -1
    key("後一天", "chevron.right", w - 81, 0, 36, 28, #selector(moveDay(_:))).tag = 1
    key("開啟行事曆 App", "arrow.up.right.square", w - 43, 0, 35, 28, #selector(launch))
    if CommandLine.arguments.contains("--time-test") || !Self.allowed {
      let status = EKEventStore.authorizationStatus(for: .event)
      let denied = status == .denied || status == .restricted
      text("查看當天行程", 0, 60, w, 16)
      text("Island 只讀取行程，不會更動內容。", 0, 88, w, 12, .lightGray)
      key(
        denied ? "開啟隱私權設定" : "連接行事曆", "", w / 2 - 81, 124, 162, 33, #selector(connect), mint, true)
      return
    }
    let hint = text("正在讀取行程…", 0, 91, w, 13, .lightGray)
    let request = requestID
    Self.queue.async { [weak self] in
      let store = Self.store
      let query = store.predicateForEvents(
        withStart: interval.start, end: interval.end, calendars: nil)
      let clock = DateFormatter()
      clock.dateFormat = "HH:mm"
      let rows = store.events(matching: query).filter { $0.status != .canceled }.sorted {
        $0.startDate < $1.startDate
      }.map { e in
        (
          e.isAllDay ? "全天" : e.startDate < interval.start ? "跨日" : clock.string(from: e.startDate),
          e.title ?? "未命名行程"
        )
      }
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.requestID == request else { return }
        hint.removeFromSuperview()
        self.list(rows)
      }
    }
  }
  func list(_ rows: [(String, String)]) {
    if rows.isEmpty {
      text("這一天沒有行程", 0, 90, w, 14, .lightGray)
      return
    }
    let scroll = NSScrollView(frame: NSRect(x: 15, y: 35, width: w - 30, height: 152))
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    let doc = Flipped(frame: NSRect(x: 0, y: 0, width: w - 47, height: CGFloat(rows.count) * 32))
    for (i, row) in rows.enumerated() {
      let y = CGFloat(i) * 32 + 4
      let time = text(row.0, 0, y, 62, 12, mint)
      let title = text(row.1, 72, y, w - 125, 13)
      title.alignment = .left
      title.toolTip = row.1
      doc.addSubview(time)
      doc.addSubview(title)
    }
    scroll.documentView = doc
    addSubview(scroll)
  }
}

extension Island {
  func timeTest() {
    countdown.playSound = {}

    func wait(_ n: Double) { RunLoop.main.run(until: Date().addingTimeInterval(n)) }
    func snap(_ name: String) {
      view.displayIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: name + ".png"))
    }
    let initial = view.frame
    let center = islandFrame.midX
    countdown.set(1500)
    countdown.remaining = 750
    startClock()
    position()
    precondition(!timerStrip.isHidden && countdown.compactTime == "12:30")
    precondition(view.frame.width == initial.width + 84 && islandFrame.midX == center)
    snap("compact-timer")
    let clockFrame = islandFrame
    let hit = view.hitTest(view.convert(NSPoint(x: clockButton.frame.midX, y: clockButton.frame.midY), to: stage))
    precondition(hit === clockButton)
    clockButton.performClick(nil)
    let frozen = countdown.remaining
    wait(0.1)
    refreshClock()
    precondition(!countdown.running && countdown.alarm == nil && countdown.remaining == frozen)
    precondition(islandFrame == clockFrame && !clockButton.isHidden && !expanded)
    snap("compact-paused")
    clockButton.performClick(nil)
    precondition(countdown.running && countdown.alarm != nil && islandFrame == clockFrame)
    countdown.set(1500)
    refreshClock()
    precondition(timerStrip.isHidden && view.frame == initial)
    countdown.set(36000)
    startClock()
    position()
    precondition(countdown.compactTime == "10:00:00" && islandFrame.midX == center)
    precondition(view.frame.width == initial.width + 120)
    snap("compact-hours")
    countdown.set(1500)
    expanded = true
    progress = 1
    systemMode = true
    layout()
    wait(0.2)
    tick()
    let bar = body.subviews.compactMap { $0 as? NSButton }.filter { $0.frame.minY >= 160 }
    precondition(bar.count == 6 && bar.allSatisfy { $0.title.isEmpty && $0.image != nil })
    snap("toolbar13")
    bar[3].performClick(nil)
    let t = tools!
    let presets = t.subviews.compactMap { $0 as? NSButton }.filter { $0.action == #selector(TimePage.preset(_:)) }
    precondition(presets.map { $0.tag } == [60, 300, 600, 3600])
    precondition(presets.last?.attributedTitle.string == "1 小時")
    presets.last!.performClick(nil)
    precondition(countdown.label == "01:00:00" && t.digits.map { $0.stringValue } == ["01", "00", "00"])
    snap("timer13")
    let plus = NSButton()
    plus.tag = 1
    t.adjust(plus)
    precondition(countdown.duration == 3601)
    t.runClock()
    wait(0.1)
    t.runClock()
    precondition(!countdown.running && countdown.remaining < 3601)
    t.runClock()
    precondition(countdown.running)
    t.reset()
    countdown.set(1)
    t.runClock()
    toggle()
    wait(1.2)
    precondition(timerToast && !countdown.running && countdown.remaining == 0)
    transition(refreshDashboard: false)
    wait(0.3)
    openCalendar()
    let p = tools!
    p.selected = p.calendar.date(from: DateComponents(year: 2024, month: 2, day: 1))!
    p.month()
    precondition(p.subviews.compactMap { $0 as? NSButton }.contains { $0.tag == 29 })
    p.selected = p.calendar.date(from: DateComponents(year: 2026, month: 8, day: 1))!
    p.month()
    snap("month13")
    plus.tag = 31
    p.chooseDay(plus)
    precondition(p.dayMode)
    plus.tag = 1
    p.moveDay(plus)
    precondition(p.calendar.component(.month, from: p.selected) == 9)
    p.header()
    p.list([("全天", "測試行程"), ("12:00", "午餐")])
    precondition(p.subviews.contains { $0 is NSScrollView })
    precondition(handlePanelKey(53) && !p.dayMode)
    p.today()
    snap("today13")
    precondition(handlePanelKey(53) && tools == nil)
    print(
      "Six icons, time adjustment, pause, resume, reset, collapsed alarm, leap February, six weeks, day navigation and Esc passed"
    )
  }
}
