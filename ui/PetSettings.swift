import AppKit
import UniformTypeIdentifiers

final class PetDrop: FlippedPet {
  var dropped: ((URL) -> Void)?
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    accept(sender.draggingPasteboard)
  }
  func accept(_ board: NSPasteboard) -> Bool {
    guard
      let url = board.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.first as? URL,
      let dropped = dropped
    else { return false }
    dropped(url)
    return true
  }

}
class FlippedPet: NSView {
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.windowBackgroundColor.setFill()
    bounds.fill()
  }
}
class PetSettings: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate,
  NSWindowDelegate
{
  unowned let pets: Pets
  var lib: PetLibrary { pets.library }
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 694, height: 578),
    styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
  let root = PetDrop(), table = NSTableView(), search = NSSearchField(),
    preview = PetRenderer(frame: .zero), name = NSTextField(labelWithString: "")
  let filter = NSSegmentedControl(
    labels: ["全部", "收藏", "最近"], trackingMode: .selectOne, target: nil, action: nil)
  let side = NSSegmentedControl(
    labels: ["左側", "右側"], trackingMode: .selectOne, target: nil, action: nil)
  let size = NSSegmentedControl(
    labels: ["小", "中", "大"], trackingMode: .selectOne, target: nil, action: nil)
  let otherSwitch = NSSwitch(), otherLabel = NSTextField(labelWithString: ""),
    otherIcon = NSImageView()
  let pages = FlippedPet(), timerPage = FlippedPet(), calendarPage = FlippedPet()
  lazy var keyPage = ShortcutPage(pets.host!.shortcuts)
  let tabs = NSSegmentedControl(
    labels: ["桌面寵物", "計時器", "行事曆", "快捷鍵"], trackingMode: .selectOne, target: nil, action: nil)
  let weekStart = NSSegmentedControl(
    labels: ["星期日", "星期一"], trackingMode: .selectOne, target: nil, action: nil)
  let permission = NSTextField(labelWithString: "")
  let manage = NSButton()
  let presetEditor = PresetEditor()
  let timerSound = NSSwitch(), timerBanner = NSSwitch()
  var timerAlerts: TimerAlerts { TimerAlerts(defaults: pets.defaults) }
  let enabled = NSSwitch(), motion = NSSwitch(), only = NSSwitch(), full = NSSwitch()
  var groupID: String?
  let groupPicker = NSPopUpButton(), listScroll = NSScrollView(),
    emptyGroup = NSTextField(wrappingLabelWithString: "")
  var createGroup = NSButton(), assignGroup = NSButton()
  var star = NSButton(), trash = NSButton()
  var rows = [Pet](), updating = false
  var editor: PetEditor?
  var dex: DexEditor?
  let actions = NSPopUpButton()
  @objc func openDex() {
    guard window.attachedSheet == nil else { return }
    let sheet = DexEditor(self)
    dex = sheet
    window.beginSheet(sheet.window) { [weak self] _ in self?.dex = nil }
  }
  @objc func previewAction() {
    preview.animate(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    preview.play(actions.indexOfSelectedItem, loop: true)
  }

  init(_ owner: Pets) {
    pets = owner
    super.init()
    window.title = "Island 設定"
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    if #available(macOS 13.0, *) {
      window.collectionBehavior.insert(.canJoinAllApplications)
    }
    window.contentView = pages
    configurePages()
    window.delegate = self
    let edit = NSMenu(title: "編輯")
    for (label, action, key) in [
      ("剪下", "cut:", "x"), ("複製", "copy:", "c"), ("貼上", "paste:", "v"), ("全選", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: label, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    let bar = NSMenu()
    let appMenu = NSMenu(title: "Island")
    appMenu.addItem(
      withTitle: "結束 Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for menu in [appMenu, edit] {
      let item = NSMenuItem()
      item.submenu = menu
      bar.addItem(item)
    }
    NSApp.mainMenu = bar
    window.registerForDraggedTypes([.fileURL])
    root.registerForDraggedTypes([.fileURL])
    root.dropped = { [weak self] url in self?.importFile(url) }
    func put(_ v: NSView, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
      v.frame = NSRect(x: x, y: y, width: w, height: h)
      root.addSubview(v)
    }
    func text(
      _ s: String, _ x: Double, _ y: Double, _ w: Double, _ font: Double = 13, _ bold: Bool = false
    ) {
      let t = NSTextField(labelWithString: s)
      t.font = .systemFont(ofSize: font, weight: bold ? .semibold : .regular)
      put(t, x, y, w, font + 7)
    }
    func btn(_ s: String, _ icon: String, _ x: Double, _ y: Double, _ w: Double, _ sel: Selector)
      -> NSButton
    {
      let b = NSButton(title: s, target: self, action: sel)
      b.bezelStyle = .rounded
      if !icon.isEmpty {
        b.image = NSImage(systemSymbolName: icon, accessibilityDescription: s)
        b.imagePosition = s.isEmpty ? .imageOnly : .imageLeading
      }
      put(b, x, y, w, 32)
      return b
    }
    let bg = NSVisualEffectView()
    bg.material = .sidebar
    bg.blendingMode = .withinWindow
    put(bg, 0, 0, 244, 524)
    text("角色庫", 19, 19, 105, 18, true)
    let add = btn("加入圖片", "plus", 124, 13, 110, #selector(addPet))
    add.bezelColor = .controlAccentColor
    search.placeholderString = "搜尋角色"
    search.delegate = self
    put(search, 17, 58, 210, 26)
    filter.selectedSegment = 0
    filter.target = self
    filter.action = #selector(update)
    put(filter, 14, 92, 216, 28)
    groupPicker.target = self
    groupPicker.action = #selector(pickGroup)
    groupPicker.setAccessibilityLabel("收藏資料夾")
    put(groupPicker, 13, 127, 175, 30)
    createGroup = btn("", "folder.badge.plus", 188, 126, 44, #selector(newGroup))
    createGroup.toolTip = "新增收藏資料夾"
    createGroup.setAccessibilityLabel("新增收藏資料夾")
    let sc = listScroll
    sc.drawsBackground = false
    sc.hasVerticalScroller = true
    sc.autohidesScrollers = true
    put(sc, 12, 130, 220, 273)
    let dexButton = btn(" 匯入 Petdex 網址", "link", 12, 413, 220, #selector(openDex))
    dexButton.bezelColor = .controlAccentColor
    let col = NSTableColumn(identifier: .init("pet"))
    col.width = 204
    table.addTableColumn(col)
    table.headerView = nil
    table.backgroundColor = .clear
    table.rowHeight = 54
    table.intercellSpacing = NSSize(width: 0, height: 3)
    table.style = .plain
    table.dataSource = self
    table.delegate = self
    sc.documentView = table
    emptyGroup.alignment = .center
    emptyGroup.textColor = .secondaryLabelColor
    emptyGroup.font = .systemFont(ofSize: 12)
    put(emptyGroup, 16, 236, 212, 64)
    let empty = NSTextField(labelWithString: "拖入 PNG、JPG 或 WebP")
    empty.textColor = .secondaryLabelColor
    empty.font = .systemFont(ofSize: 12)
    put(empty, 19, 456, 214, 19)
    _ = btn("結束 Island", "power", 12, 481, 122, #selector(quit))
    text("桌面寵物", 270, 18, 224, 21, true)
    put(side, 432, 15, 174, 31)
    side.setAccessibilityLabel("選擇要編輯的寵物位置")
    side.toolTip = "選擇左側或右側，再從角色庫選取角色"
    put(enabled, 626, 18, 42, 26)
    enabled.setAccessibilityLabel("顯示桌面寵物")
    let stage = NSView()
    stage.wantsLayer = true
    stage.layer?.cornerRadius = 16
    stage.layer?.backgroundColor =
      NSColor(srgbRed: 0.075, green: 0.14, blue: 0.15, alpha: 1).cgColor
    put(stage, 272, 61, 394, 145)
    let shadow = NSView(frame: NSRect(x: 155, y: 12, width: 84, height: 9))
    shadow.wantsLayer = true
    shadow.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
    shadow.layer?.cornerRadius = 5
    stage.addSubview(shadow)
    preview.frame = NSRect(x: 134, y: 12, width: 126, height: 126)
    stage.addSubview(preview)
    actions.addItems(withTitles: PetAtlas.labels)
    actions.target = self
    actions.action = #selector(previewAction)
    actions.frame = NSRect(x: 281, y: 8, width: 106, height: 27)
    stage.addSubview(actions)
    name.font = .systemFont(ofSize: 17, weight: .semibold)
    name.lineBreakMode = .byTruncatingTail
    put(name, 273, 222, 193, 26)
    assignGroup = btn("", "folder", 472, 215, 46, #selector(chooseFolder(_:)))
    assignGroup.setAccessibilityLabel("收藏至資料夾")
    star = btn("", "heart", 522, 215, 46, #selector(favorite))
    star.toolTip = "收藏或取消收藏"
    btn("", "pencil", 572, 215, 46, #selector(rename)).toolTip = "重新命名"
    trash = btn("", "trash", 622, 215, 46, #selector(remove))
    trash.toolTip = "移除自訂角色"
    let line = NSBox()
    line.boxType = .separator
    put(line, 272, 258, 394, 1)
    put(otherIcon, 273, 268, 34, 34)
    otherLabel.lineBreakMode = .byTruncatingTail
    put(otherLabel, 315, 277, 298, 21)
    put(otherSwitch, 626, 273, 42, 26)
    otherSwitch.target = self
    otherSwitch.action = #selector(toggleOther)
    text("寵物大小", 273, 319, 142)
    put(size, 456, 312, 214, 30)
    text("寵物動畫", 273, 361, 200)
    put(motion, 626, 357, 42, 26)
    text("只在動態島展開時顯示", 273, 404, 286)
    put(only, 626, 400, 42, 26)
    text("全螢幕時隱藏", 273, 447, 206)
    put(full, 626, 443, 42, 26)
    timerSound.toolTip = "計時結束時播放系統提示音"
    timerBanner.toolTip = "計時結束時在動態島顯示提醒"
    for control in [timerSound, timerBanner] {
      control.setAccessibilityLabel(control.toolTip!)
      control.target = self
      control.action = #selector(changeTimerAlert(_:))
    }
    for c in [enabled, motion, only, full, side, size] as [NSControl] {
      c.target = self
      c.action = #selector(changed)
    }
  }
  func releasePreview() {
    preview.animate(false)
    preview.show(nil)
    lib.cache.removeAllObjects()
    lib.atlases.removeAllObjects()
  }
  func windowWillClose(_ n: Notification) { window.makeFirstResponder(nil); keyPage.finish(); releasePreview() }
  func windowDidResignKey(_ n:Notification) { if keyPage.recording != nil { keyPage.finish() } }
  func controlTextDidChange(_ n: Notification) { update() }
  func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    guard rows.indices.contains(row) else { return nil }
    let p = rows[row]
    let v = NSTableCellView()
    let icon = NSImageView(frame: NSRect(x: 6, y: 6, width: 42, height: 42))
    icon.image = lib.image(p, small: true)
    v.addSubview(icon)
    let label = NSTextField(labelWithString: p.name)
    label.lineBreakMode = .byTruncatingTail
    label.frame = NSRect(x: 57, y: 17, width: 119, height: 20)
    v.addSubview(label)
    if p.favorite {
      let f = NSImageView(frame: NSRect(x: 178, y: 18, width: 16, height: 16))
      f.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: "已收藏")
      f.contentTintColor = .systemPink
      v.addSubview(f)
    }
    return v
  }
  func tableViewSelectionDidChange(_ n: Notification) {
    guard !updating, rows.indices.contains(table.selectedRow) else { return }
    var p = rows[table.selectedRow]
    p.recent = Date().timeIntervalSince1970
    do {
      try lib.save(p)
      pets.options.id = p.id
      pets.options.enabled = true
      pets.apply()
      update()
    } catch { warn(error) }
  }
  @objc func changeTimerAlert(_ sender: NSSwitch) {
    if sender === timerSound { timerAlerts.sound = sender.state == .on }
    if sender === timerBanner { timerAlerts.banner = sender.state == .on }
  }
  @objc func update() {
    timerSound.state = timerAlerts.sound ? .on : .off
    timerBanner.state = timerAlerts.banner ? .on : .off
    updating = true
    defer { updating = false }
    let o = pets.options
    enabled.state = o.enabled ? .on : .off
    motion.state = o.animate ? .on : .off
    only.state = o.onlyOpen ? .on : .off
    full.state = o.hideFull ? .on : .off
    side.selectedSegment = 1 - o.side
    let here = o.side == 0 ? "右側" : "左側"
    let there = o.side == 0 ? "左側" : "右側"
    enabled.setAccessibilityLabel("顯示" + here + "寵物")
    enabled.toolTip = "顯示" + here + "寵物"
    otherSwitch.setAccessibilityLabel("顯示" + there + "寵物")
    otherSwitch.toolTip = "顯示" + there + "寵物"
    otherSwitch.state = o.otherEnabled == true ? .on : .off
    otherLabel.stringValue = there + "  ·  " + (pets.other?.name ?? "")
    otherLabel.toolTip = otherLabel.stringValue
    otherIcon.image = pets.other.flatMap { lib.image($0, small: true) }
    size.selectedSegment = [28, 36, 48].firstIndex(of: o.size) ?? 1
    let key = search.stringValue
    let mode = filter.selectedSegment
    let validGroups = Set(lib.groups.map(\.id))
    rows = lib.items.filter { p in
      if mode == 1, let target = groupID {
        let actual = p.groupID.flatMap { validGroups.contains($0) ? $0 : nil } ?? ""
        if actual != target { return false }
      }
      return
        (key.isEmpty || p.name.localizedCaseInsensitiveContains(key))
        && (mode == 0 || (mode == 1 && p.favorite) || (mode == 2 && p.recent > 0))
    }
    rows.sort {
      mode == 2
        ? $0.recent > $1.recent : $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    refreshGroups()
    table.reloadData()
    if let i = rows.firstIndex(where: { $0.id == o.id }) {
      table.selectRowIndexes([i], byExtendingSelection: false)
      table.scrollRowToVisible(i)
    } else {
      table.deselectAll(nil)
    }
    if let p = pets.current {
      name.stringValue = p.name
      let group = lib.groups.first { $0.id == p.groupID }
      assignGroup.toolTip = p.favorite ? "移動收藏 · " + (group?.name ?? "未分類") : "收藏至資料夾"
      assignGroup.image = NSImage(
        systemSymbolName: p.favorite && group != nil ? "folder.fill" : "folder",
        accessibilityDescription: "收藏至資料夾")
      if !root.isHidden { preview.load(p, lib) }
      actions.isHidden = preview.atlas == nil
      actions.selectItem(at: preview.selectedRow)
      name.toolTip = p.petdex.map { "Petdex · " + $0.slug + " · " + $0.author }
      preview.animate(
        !root.isHidden && o.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
      trash.isEnabled = UUID(uuidString: p.id) != nil
      star.image = NSImage(
        systemSymbolName: p.favorite ? "heart.fill" : "heart", accessibilityDescription: "收藏")
    }
  }
  @objc func toggleOther() {
    pets.options.otherEnabled = otherSwitch.state == .on
    pets.apply()
    update()
  }
  @objc func changed() {
    let next = 1 - side.selectedSegment
    if next != pets.options.side {
      pets.options.selectSide(next)
      pets.apply()
      update()
      return
    }
    pets.options.enabled = enabled.state == .on
    pets.options.animate = motion.state == .on
    pets.options.onlyOpen = only.state == .on
    pets.options.hideFull = full.state == .on
    pets.options.size = [28, 36, 48][size.selectedSegment]
    pets.apply()
    update()
  }
  func warn(_ error: Error) {
    let a = NSAlert()
    a.messageText = error.localizedDescription
    a.beginSheetModal(for: window)
  }
  @objc func favorite() {
    guard var p = pets.current else { return }
    p.favorite.toggle()
    if !p.favorite {
      p.groupID = nil
    } else if filter.selectedSegment == 1, let id = groupID {
      p.groupID = id.isEmpty ? nil : id
    }
    do {
      try lib.save(p)
      update()
    } catch { warn(error) }
  }
  @objc func rename() {
    guard var p = pets.current else { return }
    let a = NSAlert()
    a.messageText = "重新命名角色"
    let f = NSTextField(string: p.name)
    f.frame = NSRect(x: 0, y: 0, width: 240, height: 26)
    a.accessoryView = f
    a.addButton(withTitle: "儲存")
    a.addButton(withTitle: "取消")
    a.window.initialFirstResponder = f
    a.beginSheetModal(for: window) { r in
      guard r == .alertFirstButtonReturn else { return }
      p.name = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      do {
        try self.lib.save(p)
        self.update()
      } catch { self.warn(error) }
    }
  }
  @objc func remove() {
    guard let p = pets.current, UUID(uuidString: p.id) != nil else { return }
    let a = NSAlert()
    a.messageText = "將「" + p.name + "」移至垃圾桶？"
    a.informativeText = "只移除角色庫中的副本，原始圖片會保留。"
    a.addButton(withTitle: "移除")
    a.addButton(withTitle: "取消")
    a.beginSheetModal(for: window) { r in
      guard r == .alertFirstButtonReturn else { return }
      do {
        try FileManager.default.trashItem(at: self.lib.folder(p), resultingItemURL: nil)
        self.lib.items.removeAll { $0.id == p.id }
        if self.pets.options.otherID == p.id {
          self.pets.options.otherID = "mochi"
          self.pets.options.otherEnabled = false
        }
        self.pets.options.id = "miso"
        self.pets.options.enabled = false
        self.pets.apply()
        self.update()
      } catch { self.warn(error) }
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func addPet() {
    let dialog = NSOpenPanel()
    dialog.allowedContentTypes = [.png, .jpeg, .webP]
    dialog.canChooseDirectories = false
    dialog.beginSheetModal(for: window) { r in
      if r == .OK, let u = dialog.url { self.importFile(u) }
    }
  }
  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  @objc func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    root.accept(sender.draggingPasteboard)
  }

  // NSOpenPanel can still be the attached sheet inside its completion handler.
  // Keep the selected URL until AppKit actually detaches it, including slow transitions.
  private var waiting = [URL]()
  private var scheduled = false
  func importFile(_ url: URL) {
    if root.isHidden {
      tabs.selectedSegment = 0
      selectPage()
    }
    waiting.append(url)
    drainImports()
  }
  private func drainImports() {
    guard !scheduled, !waiting.isEmpty else { return }
    if editor != nil { return }
    if window.attachedSheet != nil {
      scheduled = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
        self?.scheduled = false
        self?.drainImports()
      }
      return
    }
    let url = waiting.removeFirst()
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let image = PetImage.read(url) else {
      let alert = NSAlert()
      alert.messageText = "無法匯入「" + url.lastPathComponent + "」"
      alert.informativeText = PetError.bad.localizedDescription
      alert.beginSheetModal(for: window) { [weak self] _ in self?.drainImports() }
      return
    }
    let sheet = PetEditor(self, image, url.deletingPathExtension().lastPathComponent)
    editor = sheet
    window.beginSheet(sheet.window) { [weak self] _ in
      self?.editor = nil
      self?.drainImports()
    }
  }
}
