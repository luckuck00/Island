import AppKit

struct PetFolder: Codable {
  let id: String
  var name: String
}
extension PetLibrary {
  var folderFile: URL { root.appendingPathComponent("favorites.json") }
  func readFolders() throws {
    guard FileManager.default.fileExists(atPath: folderFile.path) else { return }
    groups = try JSONDecoder().decode([PetFolder].self, from: Data(contentsOf: folderFile))
  }
  func storeGroups(_ next: [PetFolder]) throws {
    if let error = groupError { throw error }
    let sorted = next.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    try JSONEncoder().encode(sorted).write(to: folderFile, options: .atomic)
    groups = sorted
  }
  @discardableResult func editGroup(_ id: String?, _ input: String) throws -> String {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 30,
      !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
      !["全部收藏", "未分類"].contains(name),
      !groups.contains(where: {
        $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
      })
    else {
      throw NSError(
        domain: "Island", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "請輸入 1 至 30 字的資料夾名稱，避開重複名稱、全部收藏和未分類。"])
    }
    let key = id ?? UUID().uuidString
    try storeGroups(groups.filter { $0.id != key } + [PetFolder(id: key, name: name)])
    return key
  }
  func classify(_ pet: Pet, _ id: String?) throws {
    var p = pet
    p.favorite = true
    p.groupID = id
    try save(p)
  }
}

extension PetSettings {
  func refreshGroups() {
    let visible = filter.selectedSegment == 1
    groupPicker.isHidden = !visible
    createGroup.isHidden = !visible
    listScroll.frame = NSRect(
      x: 12, y: visible ? 165 : 130, width: 220, height: visible ? 238 : 273)
    guard visible else {
      emptyGroup.isHidden = true
      return
    }
    var counts = [String: Int]()
    let valid = Set(lib.groups.map(\.id))
    var total = 0
    for p in lib.items where p.favorite {
      total += 1
      counts[p.groupID.flatMap { valid.contains($0) ? $0 : nil } ?? "", default: 0] += 1
    }
    groupPicker.removeAllItems()
    groupPicker.addItem(withTitle: "全部收藏（\(total)）")
    groupPicker.addItem(withTitle: "未分類（\(counts["",default:0])）")
    for g in lib.groups {
      groupPicker.addItem(withTitle: g.name + "（\(counts[g.id,default:0])）")
      groupPicker.lastItem?.representedObject = g.id
    }
    let idx = lib.groups.firstIndex { $0.id == groupID }
    groupPicker.selectItem(at: idx.map { $0 + 2 } ?? (groupID == "" ? 1 : 0))
    if idx != nil, let menu = groupPicker.menu {
      menu.addItem(.separator())
      menu.addItem(withTitle: "重新命名資料夾…", action: #selector(renameGroup), keyEquivalent: "")
        .target = self
      menu.addItem(withTitle: "刪除資料夾…", action: #selector(deleteGroup), keyEquivalent: "").target =
        self
    }
    groupPicker.toolTip = groupPicker.titleOfSelectedItem
    emptyGroup.isHidden = !rows.isEmpty
    emptyGroup.stringValue = search.stringValue.isEmpty ? "尚無收藏角色\n選取角色後按資料夾圖示加入" : "沒有符合搜尋的角色"
  }
  @objc func pickGroup() {
    let i = groupPicker.indexOfSelectedItem
    if i >= lib.groups.count + 2 { return }
    groupID = i == 1 ? "" : groupPicker.selectedItem?.representedObject as? String
    update()
  }
  @objc func newGroup() { promptGroup(nil, nil) }
  @objc func renameGroup() {
    if let g = lib.groups.first(where: { $0.id == groupID }) { promptGroup(g, nil) }
  }
  func promptGroup(_ group: PetFolder?, _ pet: Pet?) {
    refreshGroups()
    let a = NSAlert()
    a.messageText = group != nil ? "重新命名資料夾" : "新增收藏資料夾"
    if let p = pet { a.informativeText = "將「" + p.name + "」加入這個資料夾並收藏。" }
    let f = NSTextField(string: group?.name ?? "")
    f.frame = NSRect(x: 0, y: 0, width: 260, height: 26)
    f.placeholderString = "資料夾名稱"
    a.accessoryView = f
    a.addButton(withTitle: group == nil ? "建立" : "儲存")
    a.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    a.window.initialFirstResponder = f
    a.beginSheetModal(for: window) { r in
      guard r == .alertFirstButtonReturn else { return }
      do {
        let id = try self.lib.editGroup(group?.id, f.stringValue)
        if let p = pet { try self.lib.classify(p, id) }
        self.groupID = id
        self.search.stringValue = ""
        self.filter.selectedSegment = 1
        self.update()
      } catch {
        self.update()
        self.warn(error)
      }
    }
  }
  @objc func deleteGroup() {
    guard let g = lib.groups.first(where: { $0.id == groupID }) else { return }
    refreshGroups()
    let a = NSAlert()
    a.messageText = "刪除「" + g.name + "」資料夾？"
    a.informativeText = "裡面的角色會移至「未分類」，並保留收藏和圖片。"
    a.addButton(withTitle: "刪除").hasDestructiveAction = true
    a.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    a.beginSheetModal(for: window) { r in
      guard r == .alertFirstButtonReturn else { return }
      do {
        try self.lib.storeGroups(self.lib.groups.filter { $0.id != g.id })
        self.groupID = ""
        self.update()
      } catch { self.warn(error) }
    }
  }
  @objc func chooseFolder(_ sender: NSButton) {
    guard let pet = pets.current else { return }
    let menu = NSMenu()
    let current = lib.groups.first { $0.id == pet.groupID }
    menu.addItem(withTitle: "收藏至資料夾", action: nil, keyEquivalent: "")
    for g in [PetFolder(id: "", name: "未分類")] + lib.groups {
      let item = menu.addItem(withTitle: g.name, action: #selector(movePet(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = g.id
      if pet.favorite && g.id == (current?.id ?? "") { item.state = .on }
    }
    menu.addItem(.separator())
    menu.addItem(withTitle: "新增資料夾並加入…", action: #selector(createWithPet), keyEquivalent: "")
      .target = self
    menu.popUp(
      positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.height : 0),
      in: sender)
  }
  @objc func createWithPet() { promptGroup(nil, pets.current) }
  @objc func movePet(_ item: NSMenuItem) {
    guard let p = pets.current, let id = item.representedObject as? String else { return }
    do {
      try lib.classify(p, id.isEmpty ? nil : id)
      if filter.selectedSegment == 1 && groupID != nil { groupID = id }
      update()
    } catch { warn(error) }
  }
}
