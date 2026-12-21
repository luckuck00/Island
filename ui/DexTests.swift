import AppKit

extension PetSettings {
  func dexTest(_ temp: URL) throws {
    func wait(_ sec: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(sec)) }
    func snap(_ v: NSView, _ filename: String) throws {
      v.layoutSubtreeIfNeeded()
      v.displayIfNeeded()
      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
      v.cacheDisplay(in: v.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: filename + ".png"))
    }
    let mascot = PetImage.mascot(0)
    let ctx = CGContext(
      data: nil, width: 768, height: 1144, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for i in 0..<88 {
      ctx.draw(mascot, in: CGRect(x: i % 8 * 96 + 3, y: i / 8 * 104 + i % 6, width: 90, height: 90))
    }
    let bytes = try PetImage.png(ctx.makeImage()!)
    let fixture = try PetAtlas(data: bytes, version: 2)
    precondition(fixture.height == 104 && fixture.width == 96)
    precondition((try? PetAtlas(data: bytes, version: 1))?.height == 104)
    precondition((try? PetAtlas(data: Data(), version: 1)) == nil)
    for i in 0..<9 { precondition(fixture.row(i).count == PetAtlas.times[i].count) }
    let tiny = try PetAtlas(data: bytes, version: 2, limit: 64)
    precondition(tiny.height == 64 && tiny.cost < fixture.cost / 2)
    for i in 0..<9 {
      let row = tiny.row(i)
      precondition(row.count == PetAtlas.times[i].count && row.allSatisfy { $0.height == 64 })
    }
    let originalCount = lib.items.count
    openDex()
    wait()
    guard let editor = dex else { throw DexError.format }
    editor.url.stringValue = "https://example.org/pets/invalid"
    editor.start()
    precondition(!editor.confirm.isEnabled && editor.active == nil)
    let live = CommandLine.arguments.contains("--dex-live")
    let id = live ? "boba" : "island-test"
    editor.url.stringValue = "https://petdex.dev/pets/" + id
    if live {
      editor.start()
      for _ in 0..<200 where editor.ready == nil && !editor.fetch.isEnabled { wait(0.25) }
      guard editor.ready != nil else {
        print("Petdex error", editor.status.stringValue)
        throw DexError.network
      }
    } else {
      let item = DexEntry(
        slug: id, name: "橘子", version: 2,
        asset: "https://assets.petdex.dev/pets/island-test/sprite.png", author: "Island")
      editor.ready = (item, bytes, fixture)
      editor.present(item, fixture)
    }
    wait()
    print("preview", id, editor.ready!.2.width, editor.ready!.2.height, editor.ready!.2.ext)
    for index in 0..<9 {
      editor.popup.selectItem(at: index)
      editor.pose()
      let anim = editor.preview.sprite.animation(forKey: "cycle") as? CAKeyframeAnimation
      if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        precondition(anim?.values?.count == PetAtlas.times[index].count)
      }
    }
    editor.popup.selectItem(at: 0)
    editor.pose()
    wait()
    try snap(editor.window.contentView!, "dex-preview")
    editor.commit()
    wait()
    guard let current = pets.current, current.petdex?.slug == id else { throw DexError.format }
    let library = try PetLibrary(temp)
    precondition(library.items.count == originalCount + 1 && library.atlas(current) != nil)
    guard let host = pets.host,
      let display = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    else { throw DexError.format }
    host.panel.orderFrontRegardless()
    pets.options.hideFull = false
    pets.options.onlyOpen = false
    pets.options.side = 0
    pets.options.animate = true
    host.position()
    wait(0.35)
    let base = host.islandFrame
    let hit = NSPoint(x: pets.hoverFrame.midX, y: pets.hoverFrame.midY)
    pets.petHover(NSPoint(x: base.midX, y: base.midY))
    precondition(pets.panel.pet.sprite.animation(forKey: "gesture") == nil)
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      pets.petHover(hit)
      precondition(pets.panel.pet.sprite.animation(forKey: "gesture") == nil)
      pets.panel.pet.animate(true)
      pets.panel.pet.play(3)
    } else {
      pets.petHover(hit)
      let wave = pets.panel.pet.sprite.animation(forKey: "gesture") as? CAKeyframeAnimation
      precondition(wave?.values?.count == PetAtlas.times[3].count && !host.expanded)
    }
    precondition(pets.panel.pet.sprite.animation(forKey: "gesture") != nil)
    wait(0.9)
    precondition(
      pets.panel.pet.sprite.animation(forKey: "gesture") == nil
        && pets.panel.pet.sprite.animation(forKey: "cycle") != nil)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      pets.petHover(hit)
      precondition(pets.panel.pet.sprite.animation(forKey: "gesture") == nil)
      pets.petHover(.zero)
      pets.petHover(hit)
      precondition(pets.panel.pet.sprite.animation(forKey: "gesture") != nil)
      pets.options.otherID = pets.options.id
      pets.options.otherEnabled = true
      pets.apply()
      pets.panels[0].pet.sprite.removeAnimation(forKey: "gesture")
      pets.petHover(.zero)
      pets.petHover(NSPoint(x: base.minX - 8, y: hit.y))
      precondition(pets.panels[1].pet.sprite.animation(forKey: "gesture") != nil)
      precondition(pets.panels[0].pet.sprite.animation(forKey: "gesture") == nil)
      print("Independent hover passed")
      pets.options.hideFull = true
      pets.options.side = 1
      pets.apply()
      pets.position(base, display, false)
      // WindowServer reports the new panel's Space asynchronously after reparenting.
      for _ in 0..<20 where !pets.hoverFrame.isEmpty && !pets.panel.isOnActiveSpace { wait(0.05) }
      if !pets.hoverFrame.isEmpty {
        print("Panel visibility, Space, animation", pets.panel.isVisible, pets.panel.isOnActiveSpace, pets.panel.pet.motion, pets.panel.occlusionState.rawValue, host.panel.isOnActiveSpace, pets.panel.pet.window === pets.panel)
        pets.panel.pet.sprite.removeAnimation(forKey: "gesture")
        pets.petHover(.zero)
        pets.petHover(NSPoint(x: pets.hoverFrame.midX, y: pets.hoverFrame.midY))
        precondition(
          pets.panel.ignoresMouseEvents && pets.panel.pet.sprite.animation(forKey: "gesture") != nil
        )
        print("Separate panel hover passed")
      }
      pets.options.animate = false
      pets.position(base, display, false)
      pets.petHover(hit)
      precondition(pets.hoverFrame.isEmpty)
      print("Pet hover, hold, re-entry and disabled motion passed")
    }
    precondition(pets.panel.pet.atlas!.height <= 96)
    pets.options.hideFull = false
    pets.options.animate = true
    pets.apply()
    host.screenOff()
    precondition(host.screenSleeping && !pets.panel.pet.motion)
    host.screenOn()
    precondition(!host.screenSleeping && host.pulse?.isValid == true)
    precondition(pets.panel.pet.motion == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    host.pulse?.invalidate()
    host.clipboardWatch?.invalidate()
    pets.panel.pet.animate(false)
    precondition(pets.panel.pet.sprite.animationKeys()?.isEmpty ?? true)
    try snap(root, "dex-library")
    openDex()
    wait()
    guard let duplicate = dex else { throw DexError.format }
    duplicate.url.stringValue = editor.url.stringValue
    duplicate.start()
    precondition(duplicate.existing?.id == current.id && duplicate.active == nil)
    duplicate.commit()
    wait()
    precondition(lib.items.count == originalCount + 1)
    print(
      "Nine actions, single-shot return, offline reload, duplicate detection and animation stop passed"
    )
  }
}
