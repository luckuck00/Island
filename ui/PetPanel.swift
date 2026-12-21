import AppKit

final class StageObserver: NSObject {
  weak var island: Island?
  init(_ host: Island) { island = host }
  @objc func mouseEntered(_ event: NSEvent) { island?.passThrough() }
  @objc func mouseExited(_ event: NSEvent) { island?.passThrough() }
  @objc func mouseMoved(_ event: NSEvent) { island?.passThrough() }
}
final class PetRenderer: NSView {
  let sprite = CALayer()
  private var gestureEnd: Timer?
  var motion = false
  var atlas: PetAtlas?
  var selectedRow = 0
  private var loadedID: String?
  func load(_ p: Pet, _ library: PetLibrary, limit: Int = 256) {
    let id = p.id + "-" + String(limit)
    if loadedID == id { return }
    let sheet = library.atlas(p, limit: limit)
    show(sheet, still: sheet == nil ? library.image(p, limit: limit) : nil)
    if sprite.contents != nil { loadedID = id }
  }
  func show(_ sheet: PetAtlas?, still: NSImage? = nil) {
    loadedID = nil
    let active = motion
    animate(false)
    sprite.removeAllAnimations()
    atlas = sheet
    selectedRow = 0
    if let first = sheet?.row(0).first { sprite.contents = first } else { set(still) }
    animate(active)
  }
  func play(_ index: Int, loop: Bool = false) {
    guard let atlas = atlas, PetAtlas.times.indices.contains(index) else { return }
    let frames = atlas.row(index)
    let holds = PetAtlas.times[index]
    guard frames.count == holds.count else { return }
    gestureEnd?.invalidate()
    if loop {
      selectedRow = index
      sprite.removeAnimation(forKey: "gesture")
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      sprite.contents = frames[0]
      CATransaction.commit()
    }
    guard motion else { return }
    let total = Double(holds.reduce(0, +))
    var elapsed = 0.0
    let times = holds.map { ms -> NSNumber in
      defer { elapsed += Double(ms) }
      return NSNumber(value: elapsed / total)
    }
    let a = CAKeyframeAnimation(keyPath: "contents")
    a.calculationMode = .discrete
    a.values = frames
    a.keyTimes = times
    a.duration = total / 1000
    if loop {
      a.repeatCount = .infinity
    } else {
      // An occluded panel may defer Core Animation cleanup until it is visible again.
      let timer = Timer(timeInterval: a.duration + 0.02, repeats: false) { [weak self] _ in
        self?.sprite.removeAnimation(forKey: "gesture")
      }
      gestureEnd = timer
      RunLoop.main.add(timer, forMode: .common)
    }
    sprite.add(a, forKey: loop ? "cycle" : "gesture")
  }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.addSublayer(sprite)
    sprite.contentsGravity = .resizeAspect
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    sprite.frame = bounds.insetBy(dx: 2, dy: 3)
    CATransaction.commit()
  }
  func set(_ img: NSImage?) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    sprite.contents = img?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    CATransaction.commit()
  }
  func animate(_ enabled: Bool) {
    guard enabled != motion else { return }
    gestureEnd?.invalidate()
    motion = enabled
    sprite.removeAllAnimations()
    if enabled {
      if atlas != nil {
        play(selectedRow, loop: true)
        return
      }
      let float = CABasicAnimation(keyPath: "transform.translation.y")
      float.fromValue = -1.0
      float.toValue = 2.5
      float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      float.duration = 1.35
      float.autoreverses = true
      float.repeatCount = .infinity
      sprite.add(float, forKey: "float")
    }
  }
  func hop() {
    guard motion else { return }
    if atlas != nil {
      play(4)
      return
    }
    let jump = CAKeyframeAnimation(keyPath: "transform.translation.y")
    jump.values = [0, 2.8, 0, 1.5, 0]
    jump.duration = 0.42
    sprite.add(jump, forKey: "hop")
  }
}
final class PetPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  let pet = PetRenderer(frame: .zero)
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    contentView = pet
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
  }
}
struct PetOptions: Codable {
  var enabled = true, id = "miso", side = 0, size = 36, onlyOpen = false, animate = true,
    hideFull = true
  // Missing fields in single-pet preferences leave the opposite side off.
  var otherID: String?
  var otherEnabled: Bool?
  mutating func selectSide(_ next: Int) {
    guard next != side else { return }
    let old = (id, enabled)
    id = otherID ?? "mochi"
    enabled = otherEnabled == true
    (otherID, otherEnabled) = old
    side = next
  }
}
final class Pets: NSObject {
  let library: PetLibrary
  let panels = [PetPanel(), PetPanel()]
  var panel: PetPanel { panels[options.side] }
  var other: Pet? { library.items.first { $0.id == options.otherID } }
  func forVisiblePets(_ action: (PetRenderer, Int) -> Void) {
    for (index, item) in panels.enumerated() where !frames[index].isEmpty {
      action(item.pet, index)
    }
  }
  weak var host: Island?
  var settings: PetSettings?
  var options: PetOptions
  let defaults: UserDefaults
  var current: Pet? { library.items.first { $0.id == options.id } }
  init(_ host: Island, root: URL, defaults: UserDefaults) throws {
    self.host = host
    self.defaults = defaults
    library = try PetLibrary(root)
    options =
      defaults.data(forKey: "petOptions").flatMap {
        try? JSONDecoder().decode(PetOptions.self, from: $0)
      } ?? PetOptions()
    super.init()
    if options.side != 1 { options.side = 0 }  // Migrate legacy bottom placement to the right.
    if current == nil { options.id = "miso" }
    if other == nil {
      options.otherID = options.id == "mochi" ? "miso" : "mochi"
      options.otherEnabled = false
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    let center = NSWorkspace.shared.notificationCenter
    for n in [
      NSWorkspace.activeSpaceDidChangeNotification,
      NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, NSWorkspace.didWakeNotification,
    ] {
      center.addObserver(self, selector: #selector(refresh), name: n, object: nil)
    }
    apply()
  }
  func apply() {
    defaults.set(try? JSONEncoder().encode(options), forKey: "petOptions")
    for (i, item) in panels.enumerated() {
      item.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
      let active = i == options.side
      if active ? options.enabled : options.otherEnabled == true, let p = active ? current : other {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        let bar = max(25, screen?.safeAreaInsets.top ?? 0)
        let pixels = min(96, max(48, Int(ceil(bar * (screen?.backingScaleFactor ?? 2)))))
        item.pet.load(p, library, limit: pixels)
      } else {
        item.pet.animate(false)
        item.pet.show(nil)
      }
    }
    refresh()
  }
  private var frames = [NSRect.zero, NSRect.zero]
  var hoverFrame: NSRect { frames[options.side] }
  private var hovering = [false, false]
  private var hoverTimer: Timer?
  private func trackPets(separate: Bool) {
    for i in frames.indices where frames[i].isEmpty { hovering[i] = false }
    // A separate click-through panel receives no tracking events.
    if !separate || frames.allSatisfy({ $0.isEmpty }) {
      hoverTimer?.invalidate()
      hoverTimer = nil
    } else if hoverTimer == nil {
      let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] timer in
        guard let self = self else {
          timer.invalidate()
          return
        }
        self.petHover(NSEvent.mouseLocation)
      }
      timer.tolerance = 0.012
      RunLoop.main.add(timer, forMode: .common)
      hoverTimer = timer
    }
  }
  func petHover(_ point: NSPoint) {
    for (i, item) in panels.enumerated() {
      let pet = item.pet
      let entered =
        frames[i].contains(point) && pet.motion && pet.window?.isVisible == true
        && (pet.window?.isOnActiveSpace == true || pet.window?.occlusionState.contains(.visible) == true)
      guard entered != hovering[i] else { continue }
      hovering[i] = entered
      guard entered else { continue }
      if pet.atlas != nil { pet.play(3) } else { pet.hop() }
    }
  }
  var settle: Timer?
  @objc func refresh() {
    guard let host = host else { return }
    if host.pets === self {
      host.position()
    } else if let screen = host.panel.screen ?? NSScreen.main {
      position(host.islandFrame, screen, host.expanded)
    }
    settle?.invalidate()
    settle = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
      guard let self = self, let host = self.host, host.pets === self else { return }
      host.position()
      if !host.panel.isOnActiveSpace || !host.panel.isVisible { host.panel.orderFrontRegardless() }
    }
  }
  func suspend() {
    hoverTimer?.invalidate()
    hoverTimer = nil
    settle?.invalidate()
    for item in panels { item.pet.animate(false) }
    settings?.preview.animate(false)
    settings?.dex?.preview.animate(false)
    library.atlases.removeAllObjects()
    library.cache.removeAllObjects()
  }
  func position(_ island: NSRect, _ screen: NSScreen, _ open: Bool) {
    if host?.screenSleeping == true { host?.place(island); return }
    let p = options
    let full =
      screen.visibleFrame.maxY >= screen.frame.maxY - 1
      && screen.visibleFrame.height >= screen.frame.height - 1
    let bar =
      screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : NSStatusBar.system.thickness
    let factor: CGFloat = p.size == 28 ? 0.75 : (p.size == 48 ? 1 : 0.875)
    let edge = floor(bar * factor)
    let y = island.maxY - edge - floor((bar - edge) / 2)
    let reduced = !p.animate || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var sprites: [(PetRenderer, NSRect)] = []
    for (i, item) in panels.enumerated() {
      let enabled = i == p.side ? p.enabled : p.otherEnabled == true
      let mode = pet_mode(enabled && !(p.hideFull && full), p.onlyOpen, open, reduced)
      let frame = NSRect(
        x: i == 1 ? island.minX - edge : island.maxX, y: y, width: edge, height: edge)
      let visible = mode != 0 && screen.frame.contains(frame)
      frames[i] = visible && mode == 2 ? frame : .zero
      if !visible {
        item.pet.animate(false)
        if item.pet.superview === host?.stage { item.pet.removeFromSuperview() }
        if item.isVisible { item.orderOut(nil) }
        continue
      }
      if p.hideFull {
        if item.contentView !== item.pet {
          item.pet.removeFromSuperview()
          item.contentView = item.pet
        }
        if item.frame != frame { item.setFrame(frame, display: false) }
        if !item.isVisible { item.orderFrontRegardless() }
      } else {
        if item.contentView != nil {
          item.orderOut(nil)
          item.contentView = nil
        }
        sprites.append((item.pet, frame))
      }
      item.pet.animate(mode == 2)
    }
    host?.place(island, sprites: sprites)
    trackPets(separate: p.hideFull)
  }
  func show(on screen: NSScreen?) {
    if settings == nil { settings = PetSettings(self) }
    guard let settings = settings else { return }
    let window = settings.window
    settings.update()
    // Activating before ordering can switch Spaces to the previous settings window.
    if window.isVisible && !window.isOnActiveSpace { window.orderOut(nil) }
    if let screen = screen, !window.isVisible || window.screen != screen {
      let area = screen.visibleFrame
      let size = window.frame.size
      window.setFrameOrigin(
        NSPoint(
          x: (area.midX - size.width / 2).rounded(),
          y: (area.midY - size.height / 2).rounded()))
    }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.orderFrontRegardless()
    if window.isOnActiveSpace { NSApp.activate(ignoringOtherApps: true) }
    window.makeKeyAndOrderFront(nil)
    window.attachedSheet?.makeKey()
  }
}
extension Island {
  @objc func openSettings() {
    let pointer = NSEvent.mouseLocation
    let target =
      NSScreen.screens.first { $0.frame.contains(pointer) } ?? panel.screen ?? NSScreen.main
    if expanded { toggle() }
    if pets == nil { startPets() }
    pets?.show(on: target)
  }
  func startPets() {
    do {
      let root = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("Island/Pets")
      pets = try Pets(self, root: root, defaults: .standard)
    } catch { alert("角色庫無法開啟。" + error.localizedDescription) }
  }
}
