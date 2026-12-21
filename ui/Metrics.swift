import AppKit

struct MetricsData: Decodable {
  struct Row: Decodable {
    let name: String
    let pid: Int
    let cpu: Double?
    let rss: Double
  }
  let net: [Double]?
  let groups: [[Row]]
  let first: Bool
  static func read(_ reset: Bool) -> MetricsData? {
    guard let p = monitor_details(reset) else { return nil }
    defer { release_script(p) }
    return try? JSONDecoder().decode(Self.self, from: Data(bytes: p, count: strlen(p)))
  }
}

final class MetricsPage: NSView {
  override var isFlipped: Bool { true }
  static let queue = DispatchQueue(label: "island.system.details", qos: .utility)
  let cpu = NSTextField(labelWithString: ""), memory = NSTextField(labelWithString: "")
  let down = NSTextField(labelWithString: ""), up = NSTextField(labelWithString: "")
  let disk = NSTextField(labelWithString: "")
  let cpuSort = NSButton(), memSort = NSButton()
  let back = NSButton()
  var rows = [[NSTextField]]()
  var snapshot: MetricsData?
  var sort = 0
  private var timer: Timer?
  private var busy = false
  private let gray = NSColor(white: 0.72, alpha: 1)
  required init?(coder: NSCoder) { fatalError() }
  deinit { timer?.invalidate() }
  init(_ host: Island) {
    let w = host.body.frame.width
    super.init(frame: NSRect(x: 0, y: 0, width: w, height: 198))
    func field(
      _ f: NSTextField, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ color: NSColor,
      _ size: CGFloat = 12, _ align: NSTextAlignment = .left
    ) {
      f.frame = NSRect(x: x, y: y, width: width, height: 19)
      f.font = .monospacedDigitSystemFont(ofSize: size, weight: .medium)
      f.textColor = color
      f.alignment = align
      f.lineBreakMode = .byTruncatingTail
      f.maximumNumberOfLines = 1
      addSubview(f)
    }
    func control(_ b: NSButton, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ action: Selector) {
      b.frame = NSRect(x: x, y: y, width: width, height: 26)
      b.isBordered = false
      b.font = .systemFont(ofSize: 12, weight: .semibold)
      b.target = self
      b.action = action
      addSubview(b)
    }
    control(back, 8, 0, 34, #selector(Island.closeMetrics))
    back.target = host
    back.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "返回主面板")
    back.imagePosition = .imageOnly
    back.contentTintColor = .white
    back.toolTip = "返回主面板（Esc）"
    field(NSTextField(labelWithString: "進階系統監控"), 42, 4, 133, .white, 14)
    field(disk, 175, 6, w - 193, gray, 11, .right)
    disk.stringValue = "磁碟可用  —"
    disk.toolTip = "個人資料夾所在磁碟區的可用空間"
    field(cpu, 19, 32, w / 2 - 20, mint, 14)
    field(memory, w / 2 + 4, 32, w / 2 - 18, lilac, 14)
    cpu.toolTip = "所有核心的平均使用率"
    memory.toolTip = "估計使用量與實體記憶體總量"
    field(down, 19, 56, w / 2 - 20, .white)
    field(up, w / 2 + 4, 56, w / 2 - 18, .white)
    for f in [up, down] { f.toolTip = "Wi-Fi 與有線網路介面合計，每秒傳輸量" }
    network(nil)
    let line = NSBox(frame: NSRect(x: 18, y: 80, width: w - 36, height: 1))
    line.boxType = .separator
    addSubview(line)
    field(NSTextField(labelWithString: "用量最高的應用程式"), 19, 89, w - 202, gray, 11)
    control(cpuSort, w - 189, 84, 75, #selector(ranking(_:)))
    control(memSort, w - 107, 84, 99, #selector(ranking(_:)))
    cpuSort.toolTip = "依 CPU 排序，每個核心為 100%，多核心可超過 100%"
    memSort.toolTip = "依常駐記憶體排序，包含共用頁面"
    for i in 0..<3 {
      let r = (0..<3).map { _ in NSTextField(labelWithString: "") }
      let y = CGFloat(112 + i * 24)
      field(r[0], 19, y, w - 209, .white)
      field(r[1], w - 192, y, 69, mint, 12, .right)
      field(r[2], w - 118, y, 99, lilac, 12, .right)
      rows.append(r)
    }
    refreshTotals(host)
    paint()
    resume()
  }
  func suspend() {
    timer?.invalidate()
    timer = nil
  }
  func resume() {
    guard timer == nil else { return }
    sample(true)
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.sample(false) }
    t.tolerance = 0.08
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }
  func refreshTotals(_ host: Island) {
    cpu.stringValue =
      host.cpu.points.last.map { String(format: "CPU   %.1f%%", $0 * 100) } ?? "CPU   —"
    let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    memory.stringValue =
      host.ram.points.last.map { String(format: "記憶體  %.1f / %.0f GB", $0 * total, total) }
      ?? "記憶體   —"
  }
  func sample(_ reset: Bool) {
    guard !busy else { return }
    busy = true
    Self.queue.async { [weak self] in
      guard self != nil else { return }
      let data = MetricsData.read(reset)
      let space = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [
        .volumeAvailableCapacityKey
      ]).volumeAvailableCapacity
      DispatchQueue.main.async { [weak self] in
        guard let self = self else { return }
        self.busy = false
        self.snapshot = data
        self.disk.stringValue =
          "磁碟可用  " + (space.map { String(format: "%.1f GB", Double($0) / 1e9) } ?? "—")
        self.network(data?.net)
        self.paint()
      }
    }
  }
  func network(_ values: [Double]?) {
    func speed(_ i: Int) -> String {
      guard let v = values, v.count == 2 else { return "—" }
      let n = v[i]
      if n >= 1e9 { return String(format: "%.1f GB/s", n / 1e9) }
      if n >= 1e6 { return String(format: "%.1f MB/s", n / 1e6) }
      if n >= 1000 { return String(format: "%.1f KB/s", n / 1000) }
      return String(format: "%.0f B/s", n)
    }
    down.stringValue = "↓  下載   " + speed(0)
    up.stringValue = "↑  上傳   " + speed(1)
  }
  @objc func ranking(_ sender: NSButton) {
    sort = sender === memSort ? 1 : 0
    paint()
  }
  func paint() {
    for (i, b) in [cpuSort, memSort].enumerated() {
      let title = (i == 0 ? "CPU" : "記憶體") + (sort == i ? " ↓" : "")
      b.attributedTitle = NSAttributedString(
        string: title,
        attributes: [
          .foregroundColor: sort == i ? (i == 0 ? mint : lilac) : gray,
          .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        ])
    }
    let list = snapshot?.groups[sort] ?? []
    for (i, r) in rows.enumerated() {
      guard i < list.count else {
        for f in r {
          f.stringValue = ""
          f.toolTip = nil
        }
        if i == 0 { r[0].stringValue = snapshot?.first == false ? "暫無應用程式資料" : "正在取樣…" }
        continue
      }
      let row = list[i]
      r[0].stringValue = row.name.isEmpty ? "PID \(row.pid)" : row.name
      r[0].toolTip = row.name + " · PID \(row.pid)"
      r[1].stringValue = row.cpu.map { String(format: "%.1f%%", $0) } ?? "—"
      r[1].toolTip = cpuSort.toolTip
      r[2].stringValue =
        row.rss >= 1_073_741_824
        ? String(format: "%.2f GB", row.rss / 1_073_741_824)
        : String(format: "%.1f MB", row.rss / 1_048_576)
    }
  }
}

extension Island {
  func metricsTest() {
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func snap(_ name: String) {
      view.displayIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: name + ".png"))
    }
    expanded = true
    progress = 1
    systemMode = true
    layout()
    wait(0.2)
    tick()
    let dashboardSize = panel.frame.size
    weak var previous: MetricsPage?
    autoreleasepool {
      let entry = body.subviews.compactMap { $0 as? NSButton }.first {
        $0.action == #selector(activity)
      }!
      entry.performClick(nil)
      let page = metrics!
      previous = page
      precondition(panel.frame.size == dashboardSize && page.superview === body && !mediaVisible)
      for _ in 0..<35 where page.snapshot?.groups[0].count != 3 { wait(0.1) }
      tick()
      guard let sample = page.snapshot, sample.groups[0].count == 3, sample.groups[1].count == 3
      else { fatalError("Process counters unavailable") }
      print(
        "Network sampled", sample.net?.count == 2, "disk sampled",
        !page.disk.stringValue.contains("—"))
      precondition(
        sample.groups[0].map { $0.cpu! } == sample.groups[0].map { $0.cpu! }.sorted(by: >))
      snap("metrics-cpu")
      page.memSort.performClick(nil)
      precondition(
        page.sort == 1
          && sample.groups[1].map { $0.rss } == sample.groups[1].map { $0.rss }.sorted(by: >))
      snap("metrics-memory")
      page.back.performClick(nil)
      precondition(metrics == nil && expanded)
    }
    wait(0.15)
    print("Page released", previous == nil)
    activity()
    precondition(handlePanelKey(53) && metrics == nil && expanded)
    activity()
    toggle()
    wait(0.35)
    precondition(metrics == nil && !expanded)
    print("Same-size panel, CPU and memory sorting, back, Esc and collapse passed")
  }
}
