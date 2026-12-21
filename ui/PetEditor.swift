import AppKit

final class PetEditor: NSObject {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 484, height: 424), styleMask: [.titled],
    backing: .buffered, defer: false)
  unowned let owner: PetSettings
  let source: CGImage
  var cut: CGImage?
  let name = NSTextField(), canvas = NSImageView(), status = NSTextField(labelWithString: "")
  let background = NSSegmentedControl(
    labels: ["深色", "淺色"], trackingMode: .selectOne, target: nil, action: nil)
  let mask = NSButton(checkboxWithTitle: "自動去背", target: nil, action: nil)
  let zoom = NSSlider(value: 1, minValue: 0.4, maxValue: 2.5, target: nil, action: nil)
  let x = NSSlider(value: 0, minValue: -0.5, maxValue: 0.5, target: nil, action: nil)
  let y = NSSlider(value: 0, minValue: -0.5, maxValue: 0.5, target: nil, action: nil)
  let save = NSButton(title: "加入並使用", target: nil, action: nil)
  init(_ owner: PetSettings, _ image: CGImage, _ title: String) {
    self.owner = owner
    source = image
    super.init()
    let root = FlippedPet()
    window.contentView = root
    window.title = "加入寵物"
    window.isReleasedWhenClosed = false
    func put(_ v: NSView, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
      v.frame = NSRect(x: x, y: y, width: w, height: h)
      root.addSubview(v)
    }
    func text(_ value: String, _ x: Double, _ y: Double) {
      put(NSTextField(labelWithString: value), x, y, 125, 20)
    }
    name.stringValue = title
    text("角色名稱", 20, 20)
    put(name, 99, 15, 365, 26)
    canvas.wantsLayer = true
    canvas.layer?.cornerRadius = 12
    canvas.layer?.masksToBounds = true
    put(canvas, 20, 61, 244, 244)
    let baseline = NSView()
    baseline.wantsLayer = true
    baseline.layer?.backgroundColor = mint.withAlphaComponent(0.6).cgColor
    put(baseline, 26, 290, 232, 1)
    background.selectedSegment = 0
    put(background, 69, 314, 146, 29)
    put(mask, 285, 70, 179, 24)
    if #unavailable(macOS 14.0) {
      mask.isEnabled = false
      mask.toolTip = "自動去背需要 macOS 14 或更新版本"
    }
    for (i, item) in [zoom, x, y].enumerated() {
      let yy = 118.0 + Double(i) * 62
      text(["縮放", "水平位置", "垂直位置"][i], 287, yy)
      put(item, 285, yy + 21, 176, 23)
    }
    let reset = NSButton(title: "重設位置", target: self, action: #selector(reset))
    reset.bezelStyle = .rounded
    put(reset, 285, 311, 110, 32)
    status.textColor = .secondaryLabelColor
    status.font = .systemFont(ofSize: 12)
    put(status, 20, 345, 448, 22)
    let cancel = NSButton(title: "取消", target: self, action: #selector(cancel))
    cancel.bezelStyle = .rounded
    cancel.keyEquivalent = "\u{1b}"
    put(cancel, 253, 377, 94, 32)
    save.target = self
    save.action = #selector(commit)
    save.bezelStyle = .rounded
    save.keyEquivalent = "\r"
    put(save, 346, 377, 124, 32)
    for c in [zoom, x, y, background] as [NSControl] {
      c.target = self
      c.action = #selector(drawPreview)
    }
    mask.target = self
    mask.action = #selector(maskImage)
    drawPreview()
  }
  func image() -> CGImage {
    PetImage.fit(
      (mask.state == .on ? cut : nil) ?? source, zoom.doubleValue, x.doubleValue, y.doubleValue)
  }
  @objc func reset() {
    zoom.doubleValue = 1
    x.doubleValue = 0
    y.doubleValue = 0
    drawPreview()
  }
  @objc func drawPreview() {
    canvas.layer?.backgroundColor =
      background.selectedSegment == 0
      ? NSColor(white: 0.12, alpha: 1).cgColor : NSColor(white: 0.94, alpha: 1).cgColor
    canvas.image = NSImage(cgImage: image(), size: NSSize(width: 244, height: 244))
  }
  @objc func maskImage() {
    guard mask.state == .on, cut == nil else {
      drawPreview()
      return
    }
    guard #available(macOS 14.0, *) else { return }
    status.stringValue = "正在本機辨識主體…"
    mask.isEnabled = false
    save.isEnabled = false
    let original = source
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = try? PetImage.cutout(original)
      DispatchQueue.main.async { [weak self] in
        guard let self = self else { return }
        self.mask.isEnabled = true
        self.save.isEnabled = true
        self.cut = result
        if result == nil {
          self.mask.state = .off
          self.status.stringValue = PetError.mask.localizedDescription
        } else {
          self.status.stringValue = "可切換深淺背景，檢查去背邊緣。"
        }
        self.drawPreview()
      }
    }
  }
  @objc func cancel() { owner.window.endSheet(window) }
  @objc func commit() {
    let p = Pet(
      id: UUID().uuidString, name: name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
      recent: Date().timeIntervalSince1970)
    do {
      try owner.lib.add(p, image())
      owner.pets.options.id = p.id
      owner.pets.options.enabled = true
      owner.pets.apply()
      owner.search.stringValue = ""
      owner.filter.selectedSegment = 0
      owner.update()
      cancel()
    } catch { status.stringValue = error.localizedDescription }
  }
}
