import AppKit

final class DexEditor: NSObject, NSTextFieldDelegate {
  unowned let owner: PetSettings
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 486, height: 422), styleMask: [.titled],
    backing: .buffered, defer: false)
  let url = NSTextField(), preview = PetRenderer(frame: .zero), popup = NSPopUpButton()
  let status = NSTextField(labelWithString: ""), title = NSTextField(labelWithString: ""),
    detail = NSTextField(labelWithString: "")
  let confirm = NSButton(title: "加入並使用", target: nil, action: nil),
    fetch = NSButton(title: "預覽", target: nil, action: nil)
  var active: DexFetch?, revision = 0
  var ready: (DexEntry, Data, PetAtlas)?
  var existing: Pet?
  init(_ owner: PetSettings) {
    self.owner = owner
    super.init()
    window.title = "從 Petdex 匯入"
    window.isReleasedWhenClosed = false
    let root = FlippedPet()
    window.contentView = root
    func put(_ v: NSView, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
      v.frame = NSRect(x: x, y: y, width: w, height: h)
      root.addSubview(v)
    }
    let prompt = NSTextField(labelWithString: "Petdex 角色網址")
    prompt.font = .systemFont(ofSize: 16, weight: .semibold)
    put(prompt, 22, 18, 290, 24)
    let browse = NSButton(title: "瀏覽 Petdex ↗", target: self, action: #selector(gallery))
    browse.isBordered = false
    browse.contentTintColor = .linkColor
    put(browse, 335, 16, 135, 26)
    url.placeholderString = "https://petdex.dev/pets/…"
    url.delegate = self
    url.target = self
    url.action = #selector(start)
    put(url, 23, 52, 348, 26)
    window.initialFirstResponder = url
    fetch.target = self
    fetch.action = #selector(start)
    fetch.bezelStyle = .rounded
    put(fetch, 376, 47, 94, 34)
    let stage = NSView()
    stage.wantsLayer = true
    stage.layer?.backgroundColor =
      NSColor(srgbRed: 0.075, green: 0.14, blue: 0.15, alpha: 1).cgColor
    stage.layer?.cornerRadius = 14
    put(stage, 23, 96, 440, 193)
    preview.frame = NSRect(x: 136, y: 7, width: 168, height: 179)
    stage.addSubview(preview)
    status.textColor = .white
    status.alignment = .center
    status.maximumNumberOfLines = 3
    status.lineBreakMode = .byWordWrapping
    status.frame = NSRect(x: 16, y: 56, width: 408, height: 57)
    stage.addSubview(status)
    title.font = .systemFont(ofSize: 15, weight: .semibold)
    title.lineBreakMode = .byTruncatingTail
    put(title, 23, 305, 278, 22)
    detail.textColor = .secondaryLabelColor
    detail.lineBreakMode = .byTruncatingTail
    put(detail, 23, 331, 439, 20)
    popup.addItems(withTitles: PetAtlas.labels)
    popup.target = self
    popup.action = #selector(pose)
    put(popup, 331, 300, 135, 30)
    let back = NSButton(title: "取消", target: self, action: #selector(cancel))
    back.keyEquivalent = "\u{1b}"
    back.bezelStyle = .rounded
    put(back, 249, 371, 92, 34)
    confirm.target = self
    confirm.action = #selector(commit)
    confirm.bezelStyle = .rounded
    confirm.bezelColor = .controlAccentColor
    put(confirm, 342, 371, 128, 34)
    reset()
  }
  @objc func gallery() { NSWorkspace.shared.open(URL(string: "https://petdex.dev/")!) }
  func reset() {
    revision += 1
    active?.cancel()
    active = nil
    ready = nil
    existing = nil
    preview.animate(false)
    preview.show(nil)
    popup.isEnabled = false
    confirm.isEnabled = false
    fetch.isEnabled = true
    title.stringValue = "動畫預覽"
    detail.stringValue = "確認後儲存到本機，之後可離線使用。"
    status.stringValue = "貼上角色網址，按 Return 或「預覽」。"
    confirm.title = "加入並使用"
  }
  func controlTextDidChange(_ n: Notification) { reset() }
  @objc func start() {
    reset()
    let link = url.stringValue
    guard let slug = try? DexEntry.slug(link) else {
      status.stringValue = DexError.badURL.localizedDescription
      return
    }
    if let pet = owner.lib.items.first(where: { $0.petdex?.slug == slug }), let entry = pet.petdex,
      let atlas = owner.lib.atlas(pet)
    {
      existing = pet
      present(entry, atlas)
      return
    }
    fetch.isEnabled = false
    status.stringValue = "正在查詢 Petdex…"
    let request = revision
    active = DexFetch(URL(string: "https://petdex.dev/api/manifest")!) { [weak self] result in
      let match = Result { try DexEntry.lookup(link, result.get()) }
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.revision == request else { return }
        do {
          let entry = try match.get()
          self.download(entry, request)
        } catch { self.fail(error) }
      }
    }
  }
  func download(_ entry: DexEntry, _ request: Int) {
    guard let asset = URL(string: entry.asset) else {
      fail(DexError.badURL)
      return
    }
    status.stringValue = "正在下載動畫圖集…"
    active = DexFetch(asset) { [weak self] result in
      let prepared = Result { () throws -> (Data, PetAtlas) in
        let data = try result.get()
        return (data, try PetAtlas(data: data, version: entry.version))
      }
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.revision == request else { return }
        do {
          let (data, atlas) = try prepared.get()
          self.ready = (entry, data, atlas)
          self.present(entry, atlas)
        } catch { self.fail(error) }
      }
    }
  }
  func fail(_ error: Error) {
    reset()
    status.stringValue = error.localizedDescription
  }
  func present(_ entry: DexEntry, _ atlas: PetAtlas) {
    active = nil
    status.stringValue = ""
    confirm.isEnabled = true
    fetch.isEnabled = true
    popup.isEnabled = true
    popup.selectItem(at: 0)
    title.stringValue = existing?.name ?? entry.name
    detail.stringValue =
      (existing == nil ? "Petdex" : "已在角色庫") + "  ·  9 種動作  ·  "
      + entry.author
    if existing != nil { confirm.title = "切換角色" }
    preview.show(atlas)
    preview.animate(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }
  @objc func pose() { preview.play(popup.indexOfSelectedItem, loop: true) }
  @objc func cancel() {
    revision += 1
    active?.cancel()
    preview.animate(false)
    owner.window.endSheet(window)
  }
  @objc func commit() {
    do {
      var chosen: Pet
      if let existing = existing {
        chosen = existing
        chosen.recent = Date().timeIntervalSince1970
        try owner.lib.save(chosen)
      } else if let (item, bytes, atlas) = ready {
        chosen = try owner.lib.install(item, bytes, atlas)
      } else {
        return
      }
      owner.pets.options.id = chosen.id
      owner.pets.options.enabled = true
      owner.pets.options.animate = true
      owner.search.stringValue = ""
      owner.filter.selectedSegment = 0
      owner.pets.apply()
      owner.update()
      cancel()
    } catch { fail(error) }
  }
}
