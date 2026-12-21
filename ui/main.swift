import AppKit
import UniformTypeIdentifiers

let mint = NSColor(red: 0.36, green: 0.94, blue: 0.77, alpha: 1)
let lilac = NSColor(red: 0.76, green: 0.68, blue: 1, alpha: 1)
let apps = ["Google Chrome", "Safari", "Spotify", "Apple Music"]
let playerIDs = ["com.google.Chrome", "com.apple.Safari", "com.spotify.client", "com.apple.Music"]
struct Track: Equatable {
  let app: Int
  let win: Int
  let tab: Int
  let title: String
  var state = "unknown"
  var identity: UInt32 = 0
  func same(_ other: Track?) -> Bool {
    app == other?.app
      && (identity != 0 ? identity == other?.identity : (win == other?.win && tab == other?.tab))
  }
}
func script(_ t: Track, _ action: Int) -> NSAppleScript {
  let ptr = music_script(Int32(t.app), Int32(t.win), Int32(t.tab), Int32(action), t.identity)!
  defer { release_script(ptr) }
  return NSAppleScript(source: String(cString: ptr))!
}
var scriptError = ""
func run(_ t: Track, _ action: Int) -> String? {
  var err: NSDictionary?
  let result = script(t, action).executeAndReturnError(&err)
  scriptError = String(describing: err?["NSAppleScriptErrorNumber"] ?? "")
  if scriptError == "12" && CommandLine.arguments.contains("--probe") {
    print(err?["NSAppleScriptErrorMessage"] ?? "")
  }
  return err == nil ? result.stringValue ?? "" : nil
}
final class Graph: NSView {
  var points = [Double]()
  var ink = mint
  func push(_ v: Double) {
    points.append(v)
    if points.count > 60 { points.removeFirst() }
    needsDisplay = true
  }
  override func draw(_ rect: NSRect) {
    let line = NSBezierPath()
    for y in [2.0, 17, 32] {
      line.move(to: .init(x: 0, y: y))
      line.line(to: .init(x: bounds.width, y: y))
    }
    NSColor(white: 0.18, alpha: 1).setStroke()
    line.stroke()
    let path = NSBezierPath()
    for (i, v) in points.enumerated() {
      let p = NSPoint(
        x: bounds.width - 2 - Double(points.count - 1 - i) * (bounds.width - 4) / 59, y: 2 + v * 30)
      if i == 0 { path.move(to: p) } else { path.line(to: p) }
    }
    ink.setStroke()
    path.lineWidth = 1.8
    path.stroke()
    if !points.isEmpty {
      let p = path.currentPoint
      ink.setFill()
      NSBezierPath(ovalIn: NSRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)).fill()
    }
  }
}
final class Surface: NSView {
  override var isFlipped: Bool { true }
  override func draw(_ rect: NSRect) {
    let r = bounds.height > 60 ? 22.0 : 12.0
    NSColor.black.setFill()
    NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0, dy: -r / 2).offsetBy(dx: 0, dy: -r / 2), xRadius: r,
      yRadius: r
    ).fill()
  }
}
final class IslandButton: NSButton {
  var onPress = false
  override func mouseDown(with event: NSEvent) {
    if onPress && isEnabled { sendAction(action, to: target) } else { super.mouseDown(with: event) }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
final class Island: NSObject, NSApplicationDelegate {
  var shortcuts = ShortcutMap()
  var pets: Pets?
  var metrics: MetricsPage?
  let countdown = Countdown()
  let timerStrip = TimerStrip()
  let clockButton = IslandButton()
  var overClockButton = false
  var pointerOnClock: Bool {
    !clockButton.isHidden && clockButton.frame.contains(view.convert(panel.mouseLocationOutsideOfEventStream, from: nil))
  }
  var tools: TimePage?
  var timerToast = false
  weak var timerIcon: NSButton?
  let panel = Panel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let view = Surface(), cpu = Graph(), ram = Graph()
  let left = Gauge("cpu", mint), right = Gauge("memorychip", lilac)
  let body = Flipped(), podsButton = IslandButton()
  var pods: Pods?, checking = false, toast = false, toastTimer: Timer?, motion: Timer?,
    progress = 0.0
  var systemMode = false, automatic = true, scanning = false
  var revision = 0
  let commands = DispatchQueue(label: "island.playback", qos: .userInteractive)
  weak var playButton: NSButton?
  var testing = CommandLine.arguments.contains("--click-test")
  var testResult = ""

  var picking = false, loading = false, failures = [String](), generation = 0
  let scroll = NSScrollView()

  let usage = NSTextField(labelWithString: ""), load = NSTextField(labelWithString: "")
  let song = IslandButton(), head = IslandButton()
  var expanded = false, tracks = [Track](), chosen: Track?, monitor: Any?
  var top = 32.0
  var hoverOpened = false, waitForExit = false
  var hoverTimer: Timer?
  var testInside: Bool?
  lazy var stageObserver = StageObserver(self)
  let stage = NSView()
  var islandFrame = NSRect.zero
  var inside: Bool { testInside ?? islandFrame.contains(NSEvent.mouseLocation) }
  var onBattery = false, screenSleeping = false, skipCounters = false
  var pulse: Timer?, clipboardWatch: Timer?
  var passTimer: Timer?
  @objc func passThrough() {
    guard !screenSleeping else { return }
    let m = NSEvent.mouseLocation
    pets?.petHover(m)
    let onClock = pointerOnClock
    if overClockButton != onClock {
      overClockButton = onClock
      if onClock { hoverTimer?.invalidate() }
      else if !expanded && inside { pointerChanged(true) }
    }
    let bypass = panel.frame.contains(m) && !islandFrame.contains(m)
    panel.ignoresMouseEvents = bypass
    if !bypass {
      passTimer?.invalidate()
      passTimer = nil
    } else if passTimer == nil {
      passTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
        self?.passThrough()
      }
    }
  }
  func place(_ rect: NSRect, sprites: [(PetRenderer, NSRect)] = []) {
    islandFrame = rect
    let combined = sprites.reduce(rect) { $0.union($1.1) }
    if panel.frame != combined { panel.setFrame(combined, display: false) }
    view.frame = rect.offsetBy(dx: -combined.minX, dy: -combined.minY)
    for (sprite, side) in sprites {
      if sprite.superview !== stage { stage.addSubview(sprite) }
      sprite.frame = side.offsetBy(dx: -combined.minX, dy: -combined.minY)
      sprite.needsLayout = true
      sprite.layoutSubtreeIfNeeded()
    }
    if passTimer != nil { passThrough() }
  }
  func applicationWillTerminate(_ note: Notification) { removeShortcut() }
  var highlighted = 0
  var testBoard: NSPasteboard?
  var testCalculator = false
  func bindShortcut() -> Int32 {
    let result = installShortcut { key in
      (NSApp.delegate as? Island)?.shortcut(key)
    }
    guard result == 0 else { return 8191 }
    return shortcuts.install()
  }
  func shortcut(_ key: Int32) {
    if let page = pets?.settings?.keyPage, page.recording != nil {
      page.capture(shortcuts.values[Int(key)])
      return
    }
    if key == 12 { switchPods(); return }
    if key == 7 {
      openSettings()
      return
    }
    if key == 8 {
      bluetooth()
      return
    }
    if (9...11).contains(key) {
      let button = NSButton()
      button.tag = [3, 1, 2][Int(key) - 9]
      control(button)
      return
    }
    hoverTimer?.invalidate()
    hoverOpened = false
    if key == 2 {
      calculator()
      return
    }
    if key == 0 || !expanded { transition(refreshDashboard: key == 0) }
    guard expanded else { return }
    if (4...6).contains(key) {
      showingHistory = false
      clip = nil
      picking = false
      tools = nil
      metrics = nil
      if key == 4 { activity() } else if key == 5 { openTimer() } else { openCalendar() }
    }
    if key == 1 { showClip() }
    if key == 3 {
      showingHistory = false
      clip = nil
      pick()
    }
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(nil)
  }
  func handlePanelKey(_ code: UInt16) -> Bool {
    guard expanded else { return false }
    if code == 53 {
      if tools != nil {
        tools?.goBack()
        return true
      }
      if metrics != nil {
        closeMetrics()
        return true
      }
      toggle()
      return true
    }
    guard showingHistory && clip == nil && !history.isEmpty else { return false }
    switch code {
    case 125, 126:
      highlighted = (highlighted + history.count + (code == 125 ? 1 : -1)) % history.count
      layout()
    case 36, 76:
      if restore(highlighted, testBoard ?? .general) { toggle() }
    default: return false
    }
    return true
  }
  func setupInput() {
    stage.addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
        owner: stageObserver, userInfo: nil))
    panel.acceptsMouseMovedEvents = true
    view.addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self,
        userInfo: nil))
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      if let self = self, event.window === self.panel,
        event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty,
        self.handlePanelKey(event.keyCode)
      {
        return nil
      }
      return event
    }
    let code = bindShortcut()
    if code != 0 {
      let failed = ShortcutMap.names.indices.filter { (code & (1 << $0)) != 0 }.map {
        ShortcutMap.names[$0]
      }
      alert("無法註冊「" + failed.joined(separator: "、") + "」，請到設定的快捷鍵分頁重新指定。")
    }
  }
  @objc func mouseEntered(_ event: NSEvent) { pointerChanged(true) }
  @objc func mouseExited(_ event: NSEvent) { pointerChanged(false) }
  func pointerChanged(_ entered: Bool) {
    hoverTimer?.invalidate()
    if !entered { waitForExit = false }
    if entered ? (expanded || waitForExit) : (!expanded || !hoverOpened) { return }
    hoverTimer = Timer.scheduledTimer(withTimeInterval: entered ? 0.2 : 0.4, repeats: false) {
      [weak self] _ in
      guard let self = self, self.inside == entered else { return }
      if entered && !self.expanded && !self.waitForExit && !self.pointerOnClock {
        self.toggle()
        self.hoverOpened = true
        self.pets?.forVisiblePets { pet, _ in pet.play(3) }
        self.head.setAccessibilityLabel("固定監控面板")
      } else if !entered && self.expanded && self.hoverOpened {
        self.toggle()
      }
    }
  }
  @objc func pressHeader() {
    if expanded && hoverOpened {
      hoverOpened = false
      hoverTimer?.invalidate()
      head.setAccessibilityLabel("收合監控面板")
      panel.makeKeyAndOrderFront(nil)
    } else {
      toggle()
    }
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    panel.contentView = stage
    stage.addSubview(view)
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    panel.hidesOnDeactivate = false
    panel.appearance = NSAppearance(named: .darkAqua)
    ram.ink = lilac
    layout()
    tick()
    if CommandLine.arguments.contains("--time-test") {
      timeTest()
      exit(0)
    }
    if CommandLine.arguments.contains("--route-test") { routeTest(); exit(0) }
    if CommandLine.arguments.contains("--metrics-test") {
      metricsTest()
      exit(0)
    }
    if CommandLine.arguments.contains("--pets-test") {
      do {
        try petTest()
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    if CommandLine.arguments.contains("--events-test") {
      var fired = 0
      events.playbackChanged = { fired += 1 }
      events.start()
      for _ in 0..<10 { events.schedulePlayback() }
      RunLoop.main.run(until: Date().addingTimeInterval(0.55))
      print("audio listeners", events.hookCount, "coalesced events", fired)
      precondition(events.hookCount >= 2 && fired == 1)
      expanded = true
      scheduleMedia()
      precondition(mediaTimer?.isValid == true)
      expanded = false
      scheduleMedia()
      precondition(mediaTimer?.isValid == false)
      exit(0)
    }
    if CommandLine.arguments.contains("--input-test") {
      shortcuts.values = ShortcutMap.standard
      systemMode = true
      let code = bindShortcut()
      print("RegisterEventHotKey", code)
      fflush(stdout)
      precondition(code == 0)
      testInside = false
      precondition(checkShortcut(0) == 0 && expanded && !hoverOpened)
      precondition(checkShortcut(0) == 0 && !expanded)
      func wait(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
      testInside = true
      pointerChanged(true)
      wait(0.1)
      precondition(!expanded)
      wait(0.15)
      precondition(expanded && hoverOpened)
      testInside = false
      pointerChanged(false)
      wait(0.2)
      precondition(expanded)
      wait(0.25)
      precondition(!expanded)
      testInside = true
      pointerChanged(true)
      wait(0.25)
      pressHeader()
      testInside = false
      pointerChanged(false)
      wait(0.5)
      precondition(expanded && !hoverOpened)
      testInside = true
      toggle()
      pointerChanged(true)
      wait(0.3)
      precondition(!expanded)
      let board = NSPasteboard.withUniqueName()
      testBoard = board
      for value in ["first", "second", "third"] {
        board.clearContents()
        board.setString(value, forType: .string)
        record(board)
      }
      precondition(checkShortcut(1) == 0 && expanded && showingHistory && highlighted == 0)
      precondition(handlePanelKey(125) && highlighted == 1)
      precondition(handlePanelKey(126) && highlighted == 0)
      precondition(handlePanelKey(126) && highlighted == 2)
      precondition(handlePanelKey(36) && !expanded && board.string(forType: .string) == "first")
      precondition(!handlePanelKey(125))
      precondition(checkShortcut(3) == 0 && expanded && picking && !showingHistory)
      precondition(checkShortcut(1) == 0 && showingHistory && !picking)
      precondition(handlePanelKey(53) && !expanded)
      precondition(checkShortcut(2) == 0 && testCalculator && !expanded)
      board.releaseGlobally()
      print("Space V C M and history navigation, Return and Esc passed")
      removeShortcut()
      print("toggle, hover, delay, pin and suppression passed")
      exit(0)
    }
    if CommandLine.arguments.contains("--preview") {
      pods = try? Pods.read()
      print("pods", pods?.summary ?? "none")
      if CommandLine.arguments.contains("--probe") {
        let tabs = sources(0)
        var log = "Chrome count: " + String(tabs?.count ?? -1) + " " + scriptError
        for t in tabs ?? [] {
          let check = run(t, 4)
          log +=
            " player: "
            + (check == "found" ? "found" : check == "missing" ? "missing" : "unavailable") + " "
            + scriptError
        }
        print(log)
        try? log.write(to: URL(fileURLWithPath: "probe.txt"), atomically: true, encoding: .utf8)
      }
      func save(_ name: String) {
        view.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: name + ".png"))
      }
      Thread.sleep(forTimeInterval: 0.3)
      tick()
      save("compact")
      progress = 1

      expanded = true
      layout()
      for i in 0..<2 {
        for action in [-1, 0, 2, 3, 5, 6, 7] {
          var e: NSDictionary?
          if !script(Track(app: i, win: 1, tab: 1, title: ""), action).compileAndReturnError(&e) {
            print(e as Any)
            exit(1)
          }
        }
      }
      for _ in 0..<(CommandLine.arguments.contains("--click-test") ? 2 : 60) {
        Thread.sleep(forTimeInterval: 0.15)
        tick()
      }
      save("preview")
      if CommandLine.arguments.contains("--tools-test") {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        precondition(FileManager.default.fileExists(atPath: "/System/Applications/Calculator.app"))
        precondition(
          body.subviews.compactMap { $0 as? NSButton }.filter {
            $0.action == #selector(calculator) || $0.action == #selector(showClip)
          }.count == 2)
        let samples = [
          "最早一筆", "週五下午三點開會", "https://www.apple.com/tw/", "牛奶、咖啡豆、麵包", "請確認最新版本。", "第一行文字\n第二行文字",
        ]
        for item in samples {
          board.clearContents()
          board.setString(item, forType: .string)
          record(board)
        }
        precondition(history == Array(samples.dropFirst().reversed()))
        let old = history
        for type in [
          NSPasteboard.PasteboardType.png, .tiff, .fileURL, .init("org.nspasteboard.ConcealedType"),
        ] {
          board.clearContents()
          board.setString("略過", forType: .string)
          board.setData(Data(), forType: type)
          record(board)
          precondition(history == old)
        }
        showingHistory = true
        layout()
        save("clip")
        precondition(
          restore(3, board) && history.count == 5 && history.first == old[3]
            && board.string(forType: .string) == old[3])
        clip = old[0]
        layout()
        precondition(previewText?.string == old[0])
        closeClip()
        clearHistory()
        record(board)
        precondition(history.isEmpty)
        closeClip()
        print("Tools passed")
      }
      let expandedFrame = panel.frame
      toggle()
      RunLoop.main.run(until: Date().addingTimeInterval(0.38))
      precondition(progress == 0 && panel.frame.width < expandedFrame.width)
      toggle()
      RunLoop.main.run(until: Date().addingTimeInterval(0.42))
      precondition(progress == 1 && panel.frame == expandedFrame)
      if CommandLine.arguments.contains("--click-test") {
        panel.alphaValue = 0.01
        panel.orderFrontRegardless()
        func click(_ b: NSButton) {
          let point = b.convert(NSPoint(x: min(40, b.bounds.midX), y: 15), to: nil)
          let target = view.hitTest(point)
          print("hit", target === b, "enabled", b.isEnabled)
          precondition(target === b)
          func event(_ kind: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(
              with: kind, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
              context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
          }

          panel.sendEvent(event(.leftMouseDown))
          panel.sendEvent(event(.leftMouseUp))
          fflush(stdout)
        }
        for _ in 0..<100 where scanning { RunLoop.main.run(until: Date().addingTimeInterval(0.06)) }
        print("snapshot", tracks.count, failures, scanning)
        fflush(stdout)
        print("auto", chosen?.state ?? "none")
        if chosen != nil && chosen?.app != 2 {
          let b = playButton!
          let start = ProcessInfo.processInfo.systemUptime
          click(b)
          print("click ms", (ProcessInfo.processInfo.systemUptime - start) * 1000)
          RunLoop.main.run(until: Date().addingTimeInterval(0.6))
          print("read only playback check", testResult)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        click(song)
        for _ in 0..<100 where loading { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        print("picker", picking, loading, tracks.count, failures)
        fflush(stdout)
        precondition(picking && !loading && scroll.superview === body)
        save("picker")
        let sys = scroll.documentView!.subviews.compactMap { $0 as? NSButton }.first {
          $0.action == #selector(systemPlayer)
        }!
        if tracks.count < 2 {
          click(sys)
          precondition(systemMode && !picking)
        }
      }
      print("panel", panel.frame)
      exit(0)
    }
    panel.orderFrontRegardless()
    startPets()
    countdown.set(timerPrefs.values[3])
    position()
    if CommandLine.arguments.contains("--favorites") {
      DispatchQueue.main.async {
        self.openSettings()
        self.pets?.settings?.filter.selectedSegment = 1
        self.pets?.settings?.update()
      }
    }
    if let index = CommandLine.arguments.firstIndex(of: "--preview-pet"),
      index + 1 < CommandLine.arguments.count
    {
      let file = URL(fileURLWithPath: CommandLine.arguments[index + 1])
      DispatchQueue.main.async {
        self.openSettings()
        self.pets?.settings?.importFile(file)
      }
    }
    setupInput()
    startDetection()
    lastChange = NSPasteboard.general.changeCount
    startEnergyManagement()
    NotificationCenter.default.addObserver(
      self, selector: #selector(layout), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in if self?.expanded == true { self?.toggle() }
    }
  }
  func tick() {
    var bytes: UInt64 = 0
    defer {
      metrics?.refreshTotals(self)
      refreshClock()
    }
    let u = measure(&bytes)
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    let m = min(1, Double(bytes) / total)
    if u >= 0 {
      cpu.push(u)
      left.fraction = u
      load.stringValue = "處理器   " + String(format: "%.1f%%", 100 * u)
    }
    let hint = "處理器  \(Int((left.fraction*100).rounded()))%    記憶體  \(Int((m*100).rounded()))%"
    if head.toolTip != hint { head.toolTip = hint }
    if bytes > 0 {
      ram.push(m)
      right.fraction = m
      usage.stringValue = String(
        format: "記憶體   %.1f / %.0f GB", Double(bytes) / 1_073_741_824, total / 1_073_741_824)
    }
  }
  func label(_ field: NSTextField, _ color: NSColor, _ frame: NSRect) {
    field.frame = frame
    field.textColor = color
    field.alignment = .center
    field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    body.addSubview(field)
  }
  @discardableResult func button(
    _ title: String, _ symbol: String, _ x: Double, _ y: Double, _ width: Double, _ sel: Selector,
    _ b: NSButton = IslandButton()
  ) -> NSButton {
    b.frame = NSRect(x: x, y: y, width: width, height: 30)
    b.title = title
    b.target = self
    b.action = sel
    b.isBordered = false
    b.font = .systemFont(ofSize: 13, weight: .medium)
    b.contentTintColor = .white
    b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    b.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
    b.cell?.lineBreakMode = .byTruncatingTail
    body.addSubview(b)
    return b
  }
  lazy var outputs = SoundRoutes(self)
  let events = AudioEvents()
  var batteryTimer: Timer?, mediaTimer: Timer?, refreshAgain = false
  var lastBattery = -Double.infinity
  var lastMedia = -Double.infinity
  var mediaVisible: Bool {
    !screenSleeping && tools == nil && metrics == nil && expanded && !showingHistory && !picking && !systemMode
  }
  func startDetection() {
    outputs.refresh()
    events.devicesChanged = { [weak self] in self?.outputs.refresh(); self?.refreshPods() }
    events.playbackChanged = { [weak self] in
      guard let self = self, self.mediaVisible,
        ProcessInfo.processInfo.systemUptime - self.lastMedia > 0.6
      else { return }
      self.scan()
    }
    events.start()
    refreshPods()
  }
  func scheduleMedia() {
    mediaTimer?.invalidate()
    guard mediaVisible else { return }
    let interval = chosen == nil ? 12.0 : 6.0
    mediaTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      guard let self = self, self.mediaVisible else { return }
      self.scan()
    }
  }
  func refreshPods() {
    guard !screenSleeping else { return }
    guard !checking else {
      refreshAgain = true
      return
    }
    batteryTimer?.invalidate()
    checking = true
    DispatchQueue.global(qos: .utility).async { [self] in
      let result = Result { try Pods.read() }
      DispatchQueue.main.async {
        self.checking = false
        guard !self.screenSleeping else { return }
        let repeatSoon = self.refreshAgain
        self.refreshAgain = false
        if case .success = result { self.lastBattery = ProcessInfo.processInfo.systemUptime }
        let delay: Double
        switch result {
        case .failure: delay = 30
        case .success(.none): delay = self.events.hookCount < 2 ? 45 : 180
        case .success(.some): delay = 90
        }
        self.batteryTimer = Timer.scheduledTimer(
          withTimeInterval: repeatSoon ? 1 : delay, repeats: false
        ) { [weak self] _ in self?.refreshPods() }
        guard case .success(let current) = result else { return }
        let changed = current != self.pods
        let connected = self.pods?.name != current?.name
        self.pods = current
        guard changed else { return }
        if self.timerToast || self.outputs.notice != nil { return }
        if connected && !self.expanded && current != nil {
          self.toast = true
          self.toastTimer?.invalidate()
          self.toastTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in
            self.toast = false
            self.layout()
          }
        } else if current == nil {
          self.toast = false
        }
        self.layout()
      }
    }
  }
  @objc func bluetooth() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
  }
  func position() {
    guard let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    else { return }
    top = max(25, s.safeAreaInsets.top)
    let gap = max(0, (s.auxiliaryTopRightArea?.minX ?? 0) - (s.auxiliaryTopLeftArea?.maxX ?? 0))
    let narrow = gap + 60
    let wide = max(364, narrow)
    // Reserve equal space on both sides of the physical notch.
    let local = showLocalClock
    let extra = toast ? 0 : round((local ? 60 : countdown.stripWidth) * (1 - progress))
    let width = toast ? max(264, narrow) : round(narrow + (wide - narrow) * progress) + 2 * extra
    let h = top + (toast ? 34 : round(198 * progress)) + (extra > 0 && !local ? round(3 * (1 - progress)) : 0)
    let rect = NSRect(
      x: round(s.frame.midX - width / 2), y: s.frame.maxY - h, width: width, height: h)
    if let pets = pets { pets.position(rect, s, expanded) } else { place(rect) }
    left.frame = NSRect(x: 5, y: round((top - 22) / 2), width: 22, height: 22)
    right.frame = NSRect(x: width - 27, y: left.frame.minY, width: 22, height: 22)
    head.frame = NSRect(x: 0, y: 0, width: width, height: top)
    timerStrip.frame = view.bounds
    timerStrip.isHidden = extra == 0 || progress > 0.01
    clockButton.frame = NSRect(x: 28, y: 0, width: extra, height: top)
    clockButton.isHidden = timerStrip.isHidden || local
    updateCompactClock()
    body.frame = NSRect(x: (width - wide) / 2, y: top, width: wide, height: 198)
    body.alphaValue = toast ? 1 : progress
    body.isHidden = progress == 0 && !toast
    view.needsDisplay = true
  }
  @objc func layout() {
    if head.superview == nil {
      view.clipsToBounds = true
      clockButton.isBordered = false
      clockButton.title = ""
      clockButton.imagePosition = .imageOnly
      clockButton.target = self
      clockButton.action = #selector(toggleCompactClock)
      clockButton.onPress = true
      for v in [left as NSView, right, body, timerStrip, head, clockButton] { view.addSubview(v) }
    }
    position()
    body.subviews.forEach { $0.removeFromSuperview() }
    let width = body.frame.width
    let mid = width / 2
    let top = 0.0
    head.title = ""
    head.isBordered = false
    head.target = self
    head.action = #selector(pressHeader)
    head.setAccessibilityLabel(hoverOpened ? "固定監控面板" : expanded ? "收合監控面板" : "展開監控面板")
    if timerToast && toast {
      button("  計時結束", "timer", mid - 123, 1, 246, #selector(toggle))
      return
    }
    if toast, let message = outputs.notice {
      button(message,"airplayaudio",mid-130,0,260,#selector(toggle))
      return
    }
    if toast {
      button(pods?.summary ?? "已連線", "airpodspro", mid - 130, 0, 260, #selector(toggle))
      return
    }
    if let tools = tools {
      body.addSubview(tools)
      return
    }
    if let page = metrics {
      body.addSubview(page)
      return
    }
    if let clip = clip {
      renderClip(clip, width)
      return
    }
    if showingHistory {
      renderHistory(width)
      return
    }
    if picking {
      renderPicker(width)
      return
    }
    renderOutputs(width)
    label(load, mint, .init(x: 14, y: top + 7, width: mid - 28, height: 18))
    label(usage, lilac, .init(x: mid + 14, y: top + 7, width: mid - 28, height: 18))
    for (idx, g) in [cpu, ram].enumerated() {
      g.frame = NSRect(x: 20 + Double(idx) * mid, y: top + 31, width: mid - 40, height: 34)
      g.toolTip = "最近 60 次取樣，每秒一次"
      body.addSubview(g)
    }
    for y in [top + 74, top + 115, top + 155] {
      let sep = NSBox(frame: .init(x: 18, y: y, width: width - 36, height: 1))
      sep.boxType = .separator
      body.addSubview(sep)
    }
    button(
      systemMode ? "系統播放控制" : chosen?.title ?? "自動偵測", "music.note.list", 16, top + 120,
      width - 158, #selector(pick), song
    ).alignment = .left
    song.onPress = true
    for (i, sym) in ["backward.fill", "playpause.fill", "forward.fill"].enumerated() {
      let b = button("", sym, width - 136 + Double(i) * 41, top + 120, 38, #selector(control(_:)))
      b.tag = [3, 1, 2][i]
      (b as? IslandButton)?.onPress = true
      if i == 1 { playButton = b }
      b.toolTip = ["上一首", "播放或暫停", "下一首"][i]
      b.setAccessibilityLabel(b.toolTip!)
    }
    updateMusic()
    let items: [(String, String, Selector)] = [
      ("plus.forwardslash.minus", "計算機", #selector(calculator)),
      ("clipboard", "剪貼簿", #selector(showClip)),
      ("waveform.path.ecg", "進階系統監控", #selector(activity)),
      ("timer", "計時器", #selector(openTimer)),
      ("calendar", "行事曆", #selector(openCalendar)),
      ("gearshape", "Island 設定", #selector(openSettings)),
    ]
    let step = (width - 24) / 6
    for (i, item) in items.enumerated() {
      let b = button("", item.0, 12 + CGFloat(i) * step, top + 161, step, item.2)
      b.image = NSImage(systemSymbolName: item.0, accessibilityDescription: item.1)?
        .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
      b.toolTip = item.1
      b.setAccessibilityLabel(item.1)
      if i < 2 { (b as? IslandButton)?.onPress = true }
      if i == 3 {
        timerIcon = b
        updateTimerIcon()
      }
    }
  }
  @objc func toggle() { transition(refreshDashboard: true) }
  func transition(refreshDashboard: Bool) {
    outputs.clearNotice()
    timerToast = false
    tools = nil
    metrics = nil
    hoverTimer?.invalidate()
    hoverOpened = false
    waitForExit = expanded && inside
    if expanded && panel.isKeyWindow { panel.resignKey() }
    showingHistory = false
    clip = nil
    toast = false
    toastTimer?.invalidate()
    picking = false
    generation += 1
    expanded.toggle()
    if refreshDashboard && expanded && !systemMode
      && (!CommandLine.arguments.contains("--preview") || testing)
    {
      scan()
    }
    if !expanded { mediaTimer?.invalidate() }
    if refreshDashboard && expanded && !checking
      && ProcessInfo.processInfo.systemUptime - lastBattery > 45
      && !CommandLine.arguments.contains("--preview") && testBoard == nil
      && !CommandLine.arguments.contains("--input-test")
    {
      refreshPods()
    }
    animatePanel()
    if expanded {
      pets?.forVisiblePets { pet, _ in pet.hop() }
    } else if let p = pets {
      p.forVisiblePets { pet, side in pet.play(side == 0 ? 2 : 1) }
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func activity() {
    guard expanded, metrics == nil else { return }
    hoverOpened = false
    hoverTimer?.invalidate()
    mediaTimer?.invalidate()
    metrics = MetricsPage(self)
    layout()
    panel.makeKeyAndOrderFront(nil)
  }
  @objc func closeMetrics() {
    metrics = nil
    layout()
    scheduleMedia()
  }
  var history = [String](), lastChange = -1, showingHistory = false
  var clip: String?
  func record(_ board: NSPasteboard) {
    let change = board.changeCount
    guard change != lastChange else { return }
    lastChange = change
    let types = board.types ?? []
    guard types.contains(.string),
      !types.contains(where: { type in
        type == .fileURL || type == .png || type == .tiff
          || UTType(type.rawValue)?.conforms(to: .image) == true
          || [
            "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
          ].contains(type.rawValue)
      }), let text = board.string(forType: .string), !text.isEmpty, board.changeCount == change
    else { return }
    highlighted = 0
    let ptr = text.utf8CString.withUnsafeBytes {
      remember_text($0.baseAddress?.assumingMemoryBound(to: UInt8.self), UInt($0.count - 1))
    }
    guard let ptr = ptr else { return }
    defer { release_script(ptr) }
    guard
      let items = try? JSONDecoder().decode(
        [String].self, from: Data(bytes: ptr, count: strlen(ptr)))
    else { return }
    history = items
    if showingHistory && clip == nil { layout() }
  }
  func restore(_ index: Int, _ board: NSPasteboard) -> Bool {
    guard history.indices.contains(index) else { return false }
    let value = history[index]
    board.clearContents()
    guard board.setString(value, forType: .string) else { return false }
    record(board)
    return true
  }
  @objc func reuse(_ sender: NSButton) {
    if restore(sender.tag, .general) { toggle() }
  }
  @objc func inspectText(_ sender: NSButton) {
    guard history.indices.contains(sender.tag) else { return }
    clip = history[sender.tag]
    layout()
  }
  @objc func clearHistory() {
    highlighted = 0
    clear_history()
    history.removeAll()
    clip = nil
    layout()
  }
  func renderHistory(_ w: Double) {
    button(" 返回", "chevron.left", 10, 0, 66, #selector(closeClip)).contentTintColor = mint
    label(
      NSTextField(labelWithString: "剪貼簿  ·  " + String(history.count) + " / 5"), .white,
      NSRect(x: 70, y: 7, width: w - 140, height: 18))
    let clear = button("", "trash", w - 51, 0, 38, #selector(clearHistory))
    clear.toolTip = "清除 Island 的文字歷史，保留系統剪貼簿"
    clear.isEnabled = !history.isEmpty
    if history.isEmpty {
      label(
        NSTextField(labelWithString: "複製文字後，這裡會保留最近 5 筆"), .lightGray,
        NSRect(x: 12, y: 92, width: w - 24, height: 20))
    }
    for (i, text) in history.enumerated() {
      let y = 32 + Double(i) * 30
      let snippet = String(text.prefix(180)).components(separatedBy: .whitespacesAndNewlines).filter
      { !$0.isEmpty }.joined(separator: " ")
      let row = button(
        "  " + (snippet.isEmpty ? "空白文字" : snippet), "doc.on.doc", 18, y, w - 73,
        #selector(reuse(_:)))
      row.tag = i
      row.alignment = .left
      row.toolTip = "複製完整文字並收合"
      row.contentTintColor = i == highlighted ? mint : .white
      if i == highlighted {
        row.wantsLayer = true
        row.layer?.backgroundColor = mint.withAlphaComponent(0.12).cgColor
        row.layer?.cornerRadius = 6
      }
      let detail = button("", "chevron.right", w - 51, y, 38, #selector(inspectText(_:)))
      detail.tag = i
      detail.toolTip = "預覽與選取文字"
    }
  }
  weak var previewText: NSTextView?
  @objc func calculator() {
    if expanded { toggle() }
    if testBoard != nil {
      testCalculator = FileManager.default.fileExists(atPath: "/System/Applications/Calculator.app")
      return
    }
    if !NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calculator.app")) {
      alert("無法開啟計算機")
    }
  }
  @objc func showClip() {
    tools = nil
    metrics = nil
    picking = false
    highlighted = 0
    record(testBoard ?? .general)
    panel.makeKeyAndOrderFront(nil)
    showingHistory = true
    clip = nil
    layout()
  }
  @objc func closeClip() {
    if clip != nil {
      clip = nil
    } else {
      showingHistory = false
      scheduleMedia()
    }
    layout()
  }
  @objc func copySelection() {
    guard let text = previewText, text.selectedRange().length > 0 else { return }
    text.copy(nil)
    closeClip()
  }
  func renderClip(_ value: String, _ w: Double) {
    let back = button(" 返回", "chevron.left", 10, 0, 66, #selector(closeClip))
    back.contentTintColor = mint
    label(
      NSTextField(labelWithString: "文字預覽"), .white, NSRect(x: 70, y: 7, width: w - 140, height: 18))
    do {
      let box = NSScrollView(frame: NSRect(x: 18, y: 35, width: w - 36, height: 116))
      box.drawsBackground = false
      box.hasVerticalScroller = true
      box.autohidesScrollers = true
      let tv = NSTextView(frame: box.bounds)
      tv.isEditable = false
      tv.isSelectable = true
      tv.drawsBackground = false
      tv.isVerticallyResizable = true
      tv.isHorizontallyResizable = false
      tv.autoresizingMask = [.width]
      tv.textContainer?.widthTracksTextView = true
      tv.font = .systemFont(ofSize: 14)
      tv.textColor = .white
      tv.string = String(value.prefix(50000))
      box.documentView = tv
      body.addSubview(box)
      previewText = tv
      let hint = tv.string == value ? "拖曳選取文字" : "只顯示前 5 萬字"
      label(
        NSTextField(labelWithString: hint), .lightGray,
        NSRect(x: 18, y: 164, width: 140, height: 18))
      let copy = button(" 複製選取範圍", "doc.on.doc", w - 158, 156, 142, #selector(copySelection))
      copy.contentTintColor = mint
    }
  }
  func alert(_ message: String) {
    let a = NSAlert()
    a.messageText = message
    a.runModal()
  }
  func sources(_ i: Int) -> [Track]? {
    let id = playerIDs[i]
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
      return []
    }
    guard let raw = run(Track(app: i, win: 0, tab: 0, title: ""), -1) else { return nil }
    if i >= 2 { return [Track(app: i, win: 0, tab: 0, title: raw)] }
    return raw.split(separator: "\n").compactMap { row in
      let f = row.split(separator: "\t", maxSplits: 2)
      guard f.count == 3, let w = Int(f[0]), let t = Int(f[1]) else { return nil }
      return Track(app: i, win: w, tab: t, title: String(f[2]))
    }
  }
  func renderPicker(_ w: Double) {
    let back = button(" 返回", "chevron.left", 10, 0, 66, #selector(closePicker))
    back.contentTintColor = mint
    let heading = NSTextField(labelWithString: loading ? "正在尋找音樂來源…" : "選擇音樂來源")
    label(heading, .white, NSRect(x: 80, y: 7, width: w - 160, height: 18))
    button("", "arrow.clockwise", w - 48, 0, 34, #selector(reload)).toolTip = "重新整理"
    scroll.frame = NSRect(x: 10, y: 32, width: w - 20, height: 122)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    let list = Flipped(
      frame: NSRect(
        x: 0, y: 0, width: w - 20,
        height: CGFloat(max(4, 2 + max(1, tracks.count) + failures.count)) * 30))
    scroll.documentView = list
    body.addSubview(scroll)
    var y = 0.0
    func row(
      _ title: String, _ icon: String, _ sel: Selector, _ tag: Int = 0, _ color: NSColor = .white
    ) {
      let r = button("  " + title, icon, 5, y, w - 45, sel)
      r.tag = tag
      (r as? IslandButton)?.onPress = true
      r.alignment = .left
      r.contentTintColor = color
      r.toolTip = title
      r.removeFromSuperview()
      list.addSubview(r)
      y += 30
    }
    for (i, t) in tracks.enumerated() {
      row(
        t.app >= 2 ? apps[t.app] + " · " + t.title : t.title, t.app >= 2 ? "music.note" : "play.rectangle", #selector(choose(_:)), i,
        chosen == t ? mint : .white)
    }
    if tracks.isEmpty {
      row(
        loading ? "正在讀取播放器…" : "找不到音樂來源，點此重新整理", "magnifyingglass", #selector(reload), 0, .lightGray)
    }
    for message in failures {
      row(message, "exclamationmark.triangle", #selector(automation), 0, .systemOrange)
    }
    row("自動偵測", "waveform", #selector(autoPlayer), 0, automatic ? mint : .white)
    row("系統播放控制（目前播放器）", "airplayaudio", #selector(systemPlayer), 0, systemMode ? mint : .white)
    list.scroll(.zero)
    let slot = (w - 16) / 4
    for (i, name) in ["YouTube", "Spotify", "Apple Music", "KKBOX"].enumerated() {
      let b = button(name, "arrow.up.right", 8 + CGFloat(i) * slot, 158, slot, #selector(web(_:)))
      b.tag = i
      b.imagePosition = .noImage
      b.font = .systemFont(ofSize: 12, weight: .medium)
      b.contentTintColor = mint
      b.toolTip = "開啟 " + name + (i == 2 ? "" : " 網頁版")
    }
  }
  @objc func closePicker() {
    picking = false
    scheduleMedia()
    generation += 1
    layout()
  }
  @objc func pick() {
    tools = nil
    metrics = nil
    picking = true
    if testBoard != nil {
      layout()
      return
    }
    reload()
  }
  @objc func reload() {
    loading = true
    layout()
    scan()
  }
  @objc func autoPlayer() {
    automatic = true
    systemMode = false
    chosen = nil
    revision += 1
    closePicker()
    scan()
  }
  func updateMusic() {
    let state = chosen?.state
    let symbol =
      state == "playing" ? "pause.fill" : state == "paused" ? "play.fill" : "playpause.fill"
    playButton?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "播放或暫停")
    song.title = systemMode ? "系統播放控制" : chosen?.title ?? "自動偵測"
    song.toolTip =
      systemMode ? "控制目前的系統播放器" : (automatic ? "自動偵測 · " : "手動選取 · ") + (chosen?.title ?? "點此選擇來源")
    song.image = NSImage(
      systemSymbolName: automatic ? "waveform" : "music.note.list", accessibilityDescription: "選擇來源"
    )
    song.contentTintColor = state == "playing" ? mint : .white
  }
  func scan() {
    guard !screenSleeping else { return }
    guard !scanning && !sending else { return }
    lastMedia = ProcessInfo.processInfo.systemUptime
    scheduleMedia()
    scanning = true
    let stamp = revision
    let active = playerIDs.enumerated()
      .compactMap { idx, id in
        NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
          !$0.isTerminated && $0.isFinishedLaunching
        }) ? idx : nil
      }
    pending = Set(active)
    tracks.removeAll { !active.contains($0.app) }
    failures = []
    if active.isEmpty {
      scanning = false
      loading = false
      chosen = nil
      if picking { layout() } else { updateMusic() }
      return
    }
    for i in active {
      DispatchQueue.global(qos: .userInitiated).async {
        let snapshot = mediaSnapshot([i])
        DispatchQueue.main.async {
          self.pending.remove(i)
          self.scanning = !self.pending.isEmpty
          guard stamp == self.revision else {
            if !self.scanning && self.expanded && (!self.systemMode || self.picking) { self.scan() }
            return
          }
          self.tracks.removeAll { $0.app == i }
          self.tracks += snapshot.0
          self.tracks.sort { ($0.app, $0.win, $0.tab) < ($1.app, $1.win, $1.tab) }
          self.failures += snapshot.1
          let prior = self.tracks.first { $0.same(self.chosen) }
          if self.automatic {
            self.chosen =
              (prior?.state == "playing" ? prior : nil) ?? self.tracks.first {
                $0.state == "playing"
              } ?? (prior?.state == "paused" ? prior : nil)
              ?? self.tracks.first { $0.state == "paused" }
          } else if !self.systemMode {
            self.chosen = prior ?? self.tracks.first { $0.title == self.chosen?.title }
          }
          if !self.scanning { self.scheduleMedia() }
          self.loading = self.scanning && self.tracks.isEmpty
          if self.picking { self.layout() } else { self.updateMusic() }
        }
      }
    }
  }
  var pending = Set<Int>()
  @objc func web(_ item: NSButton) {
    closePicker()
    if item.tag == 2, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: playerIDs[3]) {
      NSWorkspace.shared.openApplication(at: app, configuration: .init())
    } else {
      let links = ["https://www.youtube.com", "https://open.spotify.com", "https://music.apple.com", "https://play.kkbox.com/"]
      NSWorkspace.shared.open(URL(string: links[item.tag])!)
    }
  }
  @objc func automation() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
  }
  @objc func systemPlayer() {
    chosen = nil
    automatic = false
    revision += 1
    systemMode = true
    closePicker()
    song.title = "系統播放控制"
    song.toolTip = "控制 macOS 目前的播放器，可能是其他 App"
  }
  @objc func choose(_ item: NSButton) {
    let t = tracks[item.tag]
    automatic = false
    systemMode = false
    revision += 1
    chosen = t
    closePicker()
  }
  var sending = false
  @objc func control(_ b: NSButton) {
    guard !sending else { return }
    let action = b.tag
    b.contentTintColor = mint
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { b.contentTintColor = .white }
    if systemMode {
      if !testing { _ = mediaKey(action) }
      return
    }
    guard let t = chosen, t.app >= 2 || t.identity != 0, t.state == "playing" || t.state == "paused"
    else {
      song.title = "找不到播放器 · 點此選擇"
      scan()
      return
    }
    let command = action == 1 ? (t.state == "playing" ? 7 : 6) : action
    sending = true
    revision += 1
    let stamp = revision
    let dry = testing
    commands.async {
      let reply = musicCommand(t, dry ? 4 : command)
      if !dry { Thread.sleep(forTimeInterval: 0.14) }
      DispatchQueue.main.async {
        self.sending = false
        if dry {
          self.testResult = reply ?? "error"
          return
        }
        if stamp == self.revision && (reply == nil || (t.app < 2 && reply != "ok")) {
          self.song.title = "播放器已變更 · 重新偵測"
        }
        if self.expanded && (!self.systemMode || self.picking) { self.scan() }
      }
    }
  }
}
let app = NSApplication.shared
let delegate = Island()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
