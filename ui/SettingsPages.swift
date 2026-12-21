import AppKit
import EventKit

extension PetSettings {
  func configurePages() {
    tabs.frame = NSRect(x: 78, y: 11, width: 538, height: 31)
    tabs.segmentStyle = .rounded
    tabs.setAccessibilityLabel("設定分類")
    for (i, icon) in ["pawprint.fill", "timer", "calendar", "keyboard"].enumerated() {
      tabs.setWidth(130, forSegment: i)
      tabs.setImage(NSImage(systemSymbolName: icon, accessibilityDescription: nil), forSegment: i)
    }
    tabs.selectedSegment = 0
    tabs.target = self
    tabs.action = #selector(selectPage)
    pages.addSubview(tabs)
    func separator(_ parent: NSView, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
      let line = NSBox(frame: NSRect(x: x, y: y, width: width, height: 1))
      line.boxType = .separator
      parent.addSubview(line)
    }
    separator(pages, 0, 53, 694)
    keyPage.isHidden = true
    pages.addSubview(keyPage)
    for page in [root, timerPage, calendarPage] {
      page.frame = NSRect(x: 0, y: 54, width: 694, height: page === root ? 524 : (page === timerPage ? 424 : 250))
      page.isHidden = page !== root
      pages.addSubview(page)
    }
    func label(
      _ page: NSView, _ value: String, _ y: CGFloat, _ size: CGFloat, _ subtle: Bool = false
    ) {
      let f = NSTextField(labelWithString: value)
      f.frame = NSRect(x: 45, y: y, width: 445, height: size + 9)
      f.font = .systemFont(ofSize: size, weight: subtle ? .regular : .semibold)
      if subtle { f.textColor = .secondaryLabelColor }
      page.addSubview(f)
    }
    for page in [timerPage, calendarPage] {
      separator(page, 44, 67, 606)
      if page === calendarPage { separator(page, 44, 146, 606) }
    }
    label(timerPage, "預設時間", 24, 21)
    presetEditor.install(timerPage, pets.host!)
    for y in [175, 252, 330] { separator(timerPage, 44, CGFloat(y), 606) }
    label(timerPage, "收合時顯示本機時間", 191, 14)
    label(timerPage, "以 24 小時制顯示到秒。計時或暫停時，優先顯示剩餘時間。", 214, 12, true)
    label(timerPage, "計時結束時播放提示音", 268, 14)
    label(timerPage, "使用 Mac 的系統提示音。", 291, 12, true)
    label(timerPage, "計時結束時顯示提示視窗", 346, 14)
    label(timerPage, "在動態島顯示短暫提醒，收合時也會出現。", 369, 12, true)
    timerSound.frame = NSRect(x: 605, y: 278, width: 42, height: 26)
    timerBanner.frame = NSRect(x: 605, y: 356, width: 42, height: 26)
    timerPage.addSubview(timerSound)
    timerPage.addSubview(timerBanner)
    label(calendarPage, "行事曆", 24, 21)
    label(calendarPage, "每週起始日", 84, 14)
    label(calendarPage, "決定動態島月曆最左邊顯示的星期。", 107, 12, true)
    weekStart.frame = NSRect(x: 451, y: 91, width: 201, height: 32)
    weekStart.setAccessibilityLabel("每週起始日")
    weekStart.target = self
    weekStart.action = #selector(changeWeek)
    calendarPage.addSubview(weekStart)
    label(calendarPage, "行程存取權", 164, 14)
    permission.frame = NSRect(x: 45, y: 187, width: 410, height: 23)
    permission.font = .systemFont(ofSize: 12)
    permission.textColor = .secondaryLabelColor
    calendarPage.addSubview(permission)
    manage.frame = NSRect(x: 478, y: 170, width: 177, height: 34)
    manage.bezelStyle = .rounded
    manage.target = self
    manage.action = #selector(calendarAccess)
    calendarPage.addSubview(manage)
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccess), name: NSApplication.didBecomeActiveNotification,
      object: nil)
  }

  @objc func selectPage() {
    let index = tabs.selectedSegment
    window.makeFirstResponder(tabs)
    root.isHidden = index != 0
    timerPage.isHidden = index != 1
    calendarPage.isHidden = index != 2
    keyPage.finish()
    keyPage.isHidden = index != 3
    let height: CGFloat = index == 0 || index == 3 ? 578 : (index == 1 ? 478 : 304)
    if pages.bounds.height != height {
      var frame = window.frame
      let diff = height - pages.bounds.height
      frame.origin.y -= diff
      frame.size.height += diff
      if let area = window.screen?.visibleFrame { frame.origin.y = max(area.minY, frame.minY) }
      window.setFrame(frame, display: true)
    }
    if index == 0 { update() } else { releasePreview() }
    if index == 2 { refreshAccess() }
  }
  @objc func changeWeek() {
    pets.defaults.set(weekStart.selectedSegment == 1, forKey: "calendar.mondayFirst")
    if let page = pets.host?.tools, !page.timerMode && !page.dayMode { page.month() }
  }
  @objc func refreshAccess() {
    guard tabs.selectedSegment == 2 else { return }
    weekStart.selectedSegment = pets.defaults.bool(forKey: "calendar.mondayFirst") ? 1 : 0
    let status = EKEventStore.authorizationStatus(for: .event)
    let connected = TimePage.allowed
    let blocked = status == .denied || status == .restricted
    permission.stringValue =
      connected ? "已連接。Island 只讀取所選日期的行程。" : (blocked ? "未獲授權。仍可使用月曆瀏覽日期。" : "尚未連接。連接後可查看所選日期的行程。")
    manage.title = connected || blocked ? "開啟隱私權設定" : "連接行事曆"
  }
  @objc func calendarAccess() {
    TimePage.manageAccess { [weak self] in self?.refreshAccess() }
  }
}
