import AppKit

extension Island {
  func petTest() throws {
    let uid = UUID().uuidString
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(uid)
    let d = UserDefaults(suiteName: uid)!
    defer {
      try? FileManager.default.removeItem(at: tmp)
      d.removePersistentDomain(forName: uid)
    }
    let p = try Pets(self, root: tmp, defaults: d)
    pets = p
    precondition(p.library.items.count == 3)
    func snap(_ v: NSView, _ name: String) throws {
      v.layoutSubtreeIfNeeded()
      v.displayIfNeeded()
      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
      v.cacheDisplay(in: v.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: name + ".png"))
    }
    shortcuts = ShortcutMap(d)
    let s = PetSettings(p)
    p.settings = s
    s.window.appearance = NSAppearance(named: .darkAqua)
    p.options.enabled = true
    p.apply()
    s.update()
    if CommandLine.arguments.contains("--keys-test") {
      s.window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      s.tabs.selectedSegment = 3
      s.selectPage()
      RunLoop.main.run(until: Date().addingTimeInterval(0.25))
      try snap(s.pages, "keys133")
      let page = s.keyPage
      precondition(page.keys.count == 13 && s.root.isHidden)
      // Use a separate test set so the running release can keep its bindings.
      shortcuts.values = Array(repeating: 0, count: 13)
      precondition(bindShortcut() == 0)
      defer { removeShortcut() }
      let chord: UInt32 = 0x1b0000 | 17
      let keyEvent = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.control, .option, .command, .shift],
        timestamp: 0, windowNumber: s.window.windowNumber, context: nil, characters: "T",
        charactersIgnoringModifiers: "T", isARepeat: false, keyCode: 17)!
      precondition(ShortcutMap.chord(keyEvent) == chord)
      page.start(page.keys[5])
      page.capture(chord)
      precondition(shortcuts.values[5] == chord && ShortcutMap(d).values[5] == chord)
      page.start(page.keys[4])
      precondition(
        checkShortcut(5) == 0 && page.recording == nil && shortcuts.values[4] == 0 && !expanded)
      precondition(checkShortcut(5) == 0 && tools?.timerMode == true)
      let original = shortcuts.values
      var invalid = original
      invalid[4] = chord
      precondition(!shortcuts.apply(invalid) && shortcuts.values == original)
      if CommandLine.arguments.contains("--occupied-test") {
        page.start(page.keys[5])
        page.capture(0x1b0000 | 33)
        precondition(shortcuts.values == original && ShortcutMap(d).values == original)
        print("Conflict rollback passed")
      }
      var moved = original
      moved[5] = 0
      moved[6] = chord
      precondition(shortcuts.apply(moved) && checkShortcut(6) == 0 && tools?.timerMode == false)
      page.start(page.keys[6])
      page.capture(0)
      precondition(checkShortcut(6) != 0 && ShortcutMap(d).values[6] == 0)
      page.start(page.keys[2])
      s.tabs.selectedSegment = 1
      s.selectPage()
      precondition(page.recording == nil && page.monitor == nil)
      print(
        "Binding, persistence, duplicate interception, action routing, removal and cancel passed")
      return
    }
    if CommandLine.arguments.contains("--alerts-test") {
      precondition(s.timerSound.state == .on && s.timerBanner.state == .on)
      var sounds = 0
      countdown.playSound = { sounds += 1 }
      for sound in [false, true] {
        for banner in [false, true] {
          countdown.set(5)
          startClock()
          s.timerSound.state = sound ? .on : .off
          s.timerBanner.state = banner ? .on : .off
          s.changeTimerAlert(s.timerSound)
          s.changeTimerAlert(s.timerBanner)
          let saved = TimerAlerts(defaults: UserDefaults(suiteName: uid)!)
          precondition(saved.sound == sound && saved.banner == banner)
          for open in [false, true] {
            expanded = open
            progress = open ? 1 : 0
            layout()
            let before = sounds
            countdown.deadline = Date.distantPast
            refreshClock()
            refreshClock()
            precondition(sounds == before + (sound ? 1 : 0))
            precondition(!countdown.running && countdown.remaining == 0)
            let hasBanner = body.subviews.compactMap { $0 as? NSTextField }.contains {
              $0.stringValue == "計時結束"
            }
            precondition(timerToast == (banner && !open) && hasBanner == (banner && open))
            toastTimer?.invalidate()
            toast = false
            timerToast = false
            countdown.set(5)
            startClock()
          }
          countdown.set(5)
        }
      }
      s.timerSound.state = .off
      s.changeTimerAlert(s.timerSound)
      s.update()
      s.window.orderFrontRegardless()
      RunLoop.main.run(until: Date().addingTimeInterval(0.25))
      let oldID = p.options.id
      try snap(s.pages, "pets132")
      for i in [1, 2, 0] {
        s.tabs.selectedSegment = i
        s.selectPage()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(s.pages.frame.height == (i == 0 ? 578 : (i == 1 ? 478 : 304)))
        precondition(
          s.root.isHidden == (i != 0) && s.timerPage.isHidden == (i != 1)
            && s.calendarPage.isHidden == (i != 2))
        if i == 1 {
          precondition(s.timerSound.state == .off && s.timerBanner.state == .on)
          let editor = s.presetEditor
          func enter(_ i: Int, _ text: String) {
            editor.fields[i].stringValue = text
            editor.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: editor.fields[i]))
          }
          for (i, value) in ["30", "00:45", "01:20:30", "99:59:59"].enumerated() { enter(i, value) }
          enter(0, "00:00:00")
          enter(1, "00:60")
          enter(2, "100:00:00")
          precondition(TimerPreferences(defaults: UserDefaults(suiteName: uid)!).values == [1800,45,4830,359999])
          countdown.set(1800)
          startClock()
          let end = countdown.deadline
          enter(0, "15")
          precondition(countdown.deadline == end && countdown.duration == 1800)
          countdown.set(3600)
          editor.clock.state = .on
          editor.toggleClock()
          precondition(timerPrefs.showClock)
          expanded = false
          progress = 0
          layout()
          precondition(timerStrip.local && clockButton.isHidden && !timerStrip.isHidden)
          try snap(view, "local-clock")
          startClock()
          refreshClock()
          precondition(!timerStrip.local && !clockButton.isHidden)
          countdown.set(3600)
          refreshClock()
          precondition(timerStrip.local && clockButton.isHidden)
          editor.reload()
          let testPage = TimePage(self, true)
          let custom = testPage.subviews.compactMap { $0 as? NSButton }.filter { $0.action == #selector(TimePage.preset(_:)) }
          precondition(custom.map { $0.tag } == [900,45,4830,359999])
          custom[2].performClick(nil)
          precondition(countdown.label == "01:20:30")
          precondition(testPage.localTime?.stringValue.count == 14)
          try snap(s.pages, "timer132")
          editor.reset()
          precondition(timerPrefs.values == TimerPreferences.initial)
        }
        if i == 2 {
          let month = TimePage(self, false)
          month.selected = month.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
          for monday in [1, 0] {
            s.weekStart.selectedSegment = monday
            s.changeWeek()
            month.month()
            let day = month.subviews.compactMap { $0 as? NSButton }.first {
              $0.action == #selector(TimePage.chooseDay(_:)) && $0.tag == 1
            }!
            precondition(monday == 1 ? day.frame.midX > 300 : day.frame.midX < 60)
          }
          try snap(s.pages, "calendar132")
        }
      }
      precondition(p.options.id == oldID)
      print("Three settings pages, window sizing, week starts and pet selection passed")
      print(
        "Defaults, persistence, mid-countdown changes, all 8 alert cases and one-shot delivery passed"
      )
      return
    }
    if CommandLine.arguments.contains("--space-test") {
      var changes = 0
      let center = NSWorkspace.shared.notificationCenter
      let token = center.addObserver(
        forName: NSWorkspace.activeSpaceDidChangeNotification,
        object: nil, queue: .main
      ) { _ in changes += 1 }
      defer { center.removeObserver(token) }
      func settle() {
        let until = Date().addingTimeInterval(0.55)
        while Date() < until,
          let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true)
        {
          NSApp.sendEvent(event)
        }
      }
      for screen in NSScreen.screens {
        for _ in 0..<2 {
          p.show(on: screen)
          settle()
          print(
            "settings", s.window.frame, "active", s.window.isOnActiveSpace, "key",
            s.window.isKeyWindow)
          guard s.window.isOnActiveSpace, s.window.isVisible, s.window.screen == screen,
            screen.visibleFrame.contains(s.window.frame), s.window.isKeyWindow
          else { throw PetError.bad }
          s.window.close()
          settle()
        }
      }
      openSettings()
      settle()
      print("last", s.window.isOnActiveSpace, s.window.isKeyWindow, "changes", changes)
      guard s.window.isOnActiveSpace, s.window.isKeyWindow, changes == 0 else { throw PetError.bad }
      return
    }
    s.window.orderFrontRegardless()
    func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
    wait()
    try snap(s.root, "settings")
    if CommandLine.arguments.contains("--dex-test") {
      try s.dexTest(tmp)
      return
    }
    precondition(p.panel.ignoresMouseEvents)
    let screen = NSScreen.main!
    let bar =
      screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : NSStatusBar.system.thickness
    precondition(s.side.segmentCount == 2)
    p.options.hideFull = false
    for side in 0...1 {
      p.options.side = side
      p.apply()
      for size in [28, 36, 48] {
        p.options.size = size
        for h in [bar, bar + 34, bar + 99, bar + 198] {
          let w: CGFloat = h == bar ? 250 : 364
          let rect = NSRect(
            x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
          p.position(rect, screen, h > bar)
          precondition(p.panel.pet.window === panel && !p.panel.isVisible)
          let f = panel.convertToScreen(p.panel.pet.frame)
          precondition(
            p.panel.pet.sprite.contents != nil && f.minY >= screen.frame.maxY - bar
              && f.maxY <= screen.frame.maxY)
          precondition(abs(f.midY - (screen.frame.maxY - bar / 2)) <= 0.5)
          precondition(side == 0 ? f.minX == rect.maxX : f.maxX == rect.minX)
        }
      }
    }
    print("24 side placement checks passed, menu bar height", bar)
    p.options.onlyOpen = true
    p.position(panel.frame, screen, false)
    precondition(!p.panel.isVisible)
    p.position(panel.frame, screen, true)
    precondition(p.panel.pet.window === panel)
    p.options.onlyOpen = false
    p.options.hideFull = true
    p.apply()
    precondition(p.panel.pet.window === p.panel)
    p.options.hideFull = false
    p.apply()
    precondition(p.panel.pet.window === panel && !p.panel.isVisible)
    p.options.side = 0
    p.options.animate = false
    p.apply()
    wait()
    try snap(stage, "full-stage")
    print("same-window mode and visibility setting switch passed")
    s.update()
    precondition(p.options.otherEnabled != true)
    s.otherSwitch.state = .on
    s.toggleOther()
    let rightID = p.options.id
    let leftID = p.options.otherID!
    s.side.selectedSegment = 0
    s.changed()
    precondition(p.options.id == leftID && p.options.otherID == rightID)
    for separate in [false, true] {
      p.options.hideFull = separate
      p.apply()
      let display = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screen
      let rect = NSRect(
        x: display.frame.midX - 120, y: display.frame.maxY - 32, width: 240, height: 32)
      p.position(rect, display, false)
      if separate && !p.panels[0].isVisible { continue }
      let bounds = p.panels.map { item in
        item.pet.window!.convertToScreen(item.pet.convert(item.pet.bounds, to: nil))
      }
      precondition(bounds[0].minX == rect.maxX && bounds[1].maxX == rect.minX)
      precondition(p.panels.allSatisfy { $0.pet.sprite.contents != nil })
    }
    p.options.hideFull = false
    p.apply()
    wait()
    try snap(s.root, "two-pets")
    try snap(stage, "two-stage")
    let saved = try JSONDecoder().decode(PetOptions.self, from: d.data(forKey: "petOptions")!)
    precondition(saved.otherEnabled == true && saved.id == leftID && saved.otherID == rightID)
    s.side.selectedSegment = 1
    s.changed()
    s.otherSwitch.state = .off
    s.toggleOther()
    precondition(
      p.options.id == rightID && p.options.enabled && p.panels[1].pet.superview !== stage)
    print("Dual placement, side editing, toggles and persistence passed")
    s.favorite()
    s.search.stringValue = "橘"
    s.update()
    precondition(s.rows.count == 1 && s.rows[0].favorite)
    let lib = p.library
    s.filter.selectedSegment = 1
    s.groupID = ""
    s.update()
    precondition(s.rows.count == 1)
    let g = try lib.editGroup(nil, "像素動物")
    precondition((try? lib.editGroup(nil, " 像素動物 ")) == nil)
    precondition((try? lib.editGroup(nil, "  ")) == nil)
    let h = try lib.editGroup(nil, "其他")
    try lib.editGroup(g, "小動物")
    s.search.stringValue = ""
    s.update()
    let item = NSMenuItem()
    item.representedObject = g
    s.movePet(item)
    wait()
    precondition(s.rows.count == 1 && s.groupID == g)
    try snap(s.root, "folders")
    let restored = try PetLibrary(tmp)
    precondition(
      restored.groups.count == 2 && restored.items.contains { $0.groupID == g && $0.favorite })
    item.representedObject = h
    s.movePet(item)
    precondition(s.rows.first?.groupID == h)
    try lib.storeGroups(lib.groups.filter { $0.id != h })
    s.groupID = ""
    s.update()
    precondition(s.rows.count == 1 && s.rows[0].favorite)
    s.filter.selectedSegment = 0
    s.update()
    print("Favorite folders: create, rename, duplicates, move, reload, delete and unfiled passed")
    var src = p.library.folder(p.current!).appendingPathComponent("idle.png")
    if let i = CommandLine.arguments.firstIndex(of: "--test-file") {
      src = URL(fileURLWithPath: CommandLine.arguments[i + 1])
      guard let decoded = PetImage.read(src) else { throw PetError.bad }
      print("ImageIO", decoded.width, decoded.height)
      let dialog = NSOpenPanel()
      var completed = false
      dialog.beginSheetModal(for: s.window) { _ in
        print("file chooser callback, sheet still attached:", s.window.attachedSheet != nil)
        s.importFile(src)
        completed = true
      }
      wait()
      wait()
      dialog.cancel(nil)
      for _ in 0..<20 where !completed { wait() }
      print("callback completed", completed)
      fflush(stdout)
    } else {
      s.importFile(src)
    }
    wait()
    wait()
    wait()
    guard let e = s.editor else { throw PetError.bad }
    if CommandLine.arguments.contains("--test-file") {
      precondition(e.name.stringValue == src.deletingPathExtension().lastPathComponent)
      print("chooser to editor passed")
      e.cancel()
      wait()
      wait()
      let board = NSPasteboard.withUniqueName()
      defer { board.releaseGlobally() }
      board.writeObjects([src as NSURL])
      precondition(s.root.accept(board))
      wait()
      wait()
      precondition(s.editor != nil)
      print("file URL drop to editor passed")
    }
    guard let e = s.editor else { throw PetError.bad }
    e.name.stringValue = "測試小橘"
    e.zoom.doubleValue = 0.92
    e.drawPreview()
    wait()
    try snap(e.window.contentView!, "import")
    e.commit()
    wait()
    let again = try Pets(self, root: tmp, defaults: d)
    precondition(
      again.current?.name == "測試小橘" && again.options.enabled && again.library.items.count == 4)
    if #available(macOS 14.0, *), CommandLine.arguments.contains("--mask-test") {
      print("Vision cutout", (try? PetImage.cutout(e.source)) != nil)
    }
    print("pet library, filtering, favorites, positioning, preview, import and persistence passed")
  }
}
