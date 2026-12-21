import AppKit
import CoreAudio
import IOBluetooth

struct OutputDevice: Equatable {
  let id: AudioDeviceID
  let uid: String
  let name: String
  let bluetooth: Bool
  var pods: Bool { bluetooth && name.localizedCaseInsensitiveContains("airpods") }
}

struct OutputList: Equatable {
  var devices: [OutputDevice] = []
  var current: AudioDeviceID = 0
  func match(_ name: String?, _ preferred: String?) -> OutputDevice? {
    let candidates = devices.filter { $0.pods || ($0.bluetooth && $0.name == name) }
    if let saved = candidates.first(where: { $0.uid == preferred }) { return saved }
    if let named = candidates.first(where: { $0.name == name }) { return named }
    return candidates.count == 1 ? candidates.first : nil
  }
}

enum MacAudio {
  static let system = AudioObjectID(kAudioObjectSystemObject)
  static func address(_ key: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal)
    -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: 0)
  }
  static func number(_ id: UInt32, _ key: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal)
    -> UInt32
  {
    var a = address(key, scope)
    var size: UInt32 = 4
    var value: UInt32 = 0
    return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : 0
  }
  static func string(_ id: UInt32, _ key: UInt32) -> String? {
    var a = address(key)
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var value: Unmanaged<CFString>?
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
  }
  static func read() -> OutputList {
    var a = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else {
      return OutputList()
    }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else {
      return OutputList()
    }
    let devices = ids.compactMap { id -> OutputDevice? in
      guard number(id, kAudioDevicePropertyDeviceIsAlive) != 0,
        number(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioDevicePropertyScopeOutput)
          != 0,
        let name = string(id, kAudioObjectPropertyName),
        let uid = string(id, kAudioDevicePropertyDeviceUID)
      else { return nil }
      let t = number(id, kAudioDevicePropertyTransportType)
      return OutputDevice(
        id: id, uid: uid, name: name,
        bluetooth: t == kAudioDeviceTransportTypeBluetooth
          || t == kAudioDeviceTransportTypeBluetoothLE)
    }
    return OutputList(
      devices: devices, current: number(system, kAudioHardwarePropertyDefaultOutputDevice))
  }
  static func select(_ device: OutputDevice) -> Bool {
    guard string(device.id, kAudioDevicePropertyDeviceUID) == device.uid else { return false }
    var a = address(kAudioHardwarePropertyDefaultOutputDevice)
    var id = device.id
    return AudioObjectSetPropertyData(system, &a, 0, nil, 4, &id) == noErr
  }
  static func reconnect(_ name: String?) -> String? {
    let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter {
      guard let n = $0.name else { return false }
      return n.localizedCaseInsensitiveContains("airpods") || n == name
    }
    guard
      let device = paired.first(where: { $0.name == name })
        ?? (paired.count == 1 ? paired.first : nil)
    else { return nil }
    if !device.isConnected() { _ = device.openConnection() }
    return device.name
  }
}

final class SoundRoutes {
  weak var host: Island?
  init(_ host: Island) { self.host = host }
  let queue = DispatchQueue(label: "island.outputs", qos: .userInitiated)
  var list = OutputList()
  var busy = false
  var notice: String?
  var expiry: Timer?
  var read = MacAudio.read
  var select = MacAudio.select
  var reconnect = MacAudio.reconnect
  var defaults = UserDefaults.standard
  var preferred: String? { defaults.string(forKey: "audio.podsUID") }
  var target: OutputDevice? { list.match(host?.pods?.name, preferred) }
  func refresh() {
    queue.async { [weak self] in
      guard let self = self else { return }
      let fresh = self.read()
      DispatchQueue.main.async {
        if !self.busy && self.list != fresh {
          self.list = fresh
          self.redraw()
        }
      }
    }
  }
  func redraw() {
    guard let h = host, h.expanded, h.metrics == nil, h.tools == nil, !h.showingHistory, !h.picking
    else { return }
    h.layout()
  }
  func clearNotice() {
    expiry?.invalidate()
    expiry = nil
    notice = nil
  }
  func show(_ text: String) {
    guard let h = host else { return }
    clearNotice()
    notice = text
    if !h.expanded && !h.timerToast {
      h.toastTimer?.invalidate()
      h.toast = true
      h.layout()
    } else if h.expanded && (h.tools != nil || h.metrics != nil || h.showingHistory || h.picking) {
      h.showTimeBanner(text)
    } else {
      redraw()
    }
    expiry = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
      guard let self = self, let host = self.host else { return }
      self.clearNotice()
      if !host.expanded && !host.timerToast {
        host.toast = false
        host.layout()
      } else {
        self.redraw()
      }
    }
  }
  func request(_ explicit: OutputDevice? = nil) {
    guard !busy, let host = host else { return }
    busy = true
    let saved = preferred
    let name = host.pods?.name ?? defaults.string(forKey: "audio.podsName")
    show(explicit == nil ? "正在切換 AirPods…" : "正在切換輸出…")
    queue.async { [self] in
      var state = read()
      var dest: OutputDevice?
      if let explicit = explicit {
        dest = state.devices.first { $0.uid == explicit.uid }
      } else {
        dest = state.match(name, saved)
        if dest == nil && state.devices.filter({ $0.pods }).count < 2, let paired = reconnect(name)
        {
          for _ in 0..<32 {
            state = read()
            dest = state.devices.first { $0.bluetooth && $0.name == paired }
            if dest != nil { break }
            Thread.sleep(forTimeInterval: 0.25)
          }
        }
      }
      var success = false
      if let d = dest {
        if state.current == d.id {
          success = true
        } else if select(d) {
          for _ in 0..<20 {
            state = read()
            if state.current == d.id && state.devices.contains(d) {
              success = true
              break
            }
            Thread.sleep(forTimeInterval: 0.1)
          }
        }
      }
      let result = state
      let chosen = dest
      let ok = success
      DispatchQueue.main.async { [self] in
        busy = false
        list = result
        if ok, let d = chosen {
          if d.pods || (d.bluetooth && d.name == name) {
            defaults.set(d.uid, forKey: "audio.podsUID")
            defaults.set(d.name, forKey: "audio.podsName")
          }
          show("輸出 · " + d.name)
        } else if explicit == nil && chosen == nil {
          show(result.devices.filter { $0.pods }.count > 1 ? "請從輸出選單選擇耳機" : "請確認 AirPods 已配對並可連線")
        } else {
          show("無法切換，請確認裝置連線")
        }
      }
    }
  }
}

extension Island {
  @objc func switchPods() { outputs.request() }
  func renderOutputs(_ width: CGFloat) {
    let device = outputs.target
    let active = device != nil && device?.id == outputs.list.current
    let name = device?.name ?? pods?.name ?? "AirPods"
    let p = button(name, "airpodspro", 12, 81, 134, #selector(switchPods), podsButton)
    p.alignment = .left
    p.toolTip =
      "切換到 " + name
      + (shortcuts.values[12] == 0 ? "" : "  " + ShortcutMap.label(shortcuts.values[12]))
    p.setAccessibilityLabel("切換到 " + name)
    p.contentTintColor = active ? mint : .white
    p.isEnabled = !outputs.busy
    var summary = pods?.summary ?? (device == nil ? "未連線" : "已連線")
    if let device = device, device.name != pods?.name { summary = active ? "使用中" : "已連線" }
    let detail = NSTextField(labelWithString: outputs.notice ?? summary)
    label(
      detail, outputs.notice != nil || pods != nil || active ? mint : .lightGray,
      .init(x: 147, y: 88, width: width - 202, height: 18))
    detail.lineBreakMode = .byTruncatingTail
    detail.alignment = .right
    detail.toolTip = detail.stringValue
    detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    let b = button("", "airplayaudio", width - 49, 81, 36, #selector(outputMenu(_:)))
    b.contentTintColor = active ? .systemBlue : .white
    b.toolTip = "選擇音訊輸出"
    b.setAccessibilityLabel("選擇音訊輸出")
    b.isEnabled = !outputs.busy
  }
  @objc func outputMenu(_ sender: NSButton) {
    hoverTimer?.invalidate()
    hoverOpened = false
    let menu = NSMenu()
    menu.addItem(withTitle: "聲音輸出", action: nil, keyEquivalent: "")
    for d in outputs.list.devices {
      let i = menu.addItem(
        withTitle: d.name, action: #selector(chooseOutput(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = d.uid
      i.state = d.id == outputs.list.current ? .on : .off
      i.image = NSImage(
        systemSymbolName: d.pods ? "airpodspro" : "speaker.wave.2", accessibilityDescription: nil)
    }
    if outputs.target == nil {
      menu.addItem(withTitle: "連接 AirPods", action: #selector(switchPods), keyEquivalent: "")
        .target = self
    }
    menu.addItem(.separator())
    menu.addItem(withTitle: "藍牙設定…", action: #selector(bluetooth), keyEquivalent: "").target = self
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
  }
  @objc func chooseOutput(_ item: NSMenuItem) {
    guard let uid = item.representedObject as? String,
      let d = outputs.list.devices.first(where: { $0.uid == uid })
    else { return }
    outputs.request(d)
  }
  func routeTest() {
    let live = MacAudio.read()
    print(
      "Outputs", live.devices.count, "current matched",
      live.devices.contains { $0.id == live.current }, "AirPods",
      live.devices.filter { $0.pods }.count)
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(
      Array(ShortcutMap.standard.prefix(12)).map { NSNumber(value: $0) }, forKey: "globalKeys.v1")
    precondition(ShortcutMap(defaults).values == ShortcutMap.standard)
    outputs.defaults = defaults
    let speaker = OutputDevice(id: 1, uid: "speaker", name: "MacBook Pro 揚聲器", bluetooth: false)
    let ear = OutputDevice(id: 2, uid: "ear", name: "AirPods Pro", bluetooth: true)
    var state = OutputList(devices: [speaker, ear], current: 1)
    var writes = 0
    outputs.read = { state }
    outputs.select = { d in
      writes += 1
      state.current = d.id
      return true
    }
    outputs.reconnect = { _ in
      state.devices.append(ear)
      return ear.name
    }
    func settle() {
      for _ in 0..<100 where outputs.busy {
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
      }
      precondition(!outputs.busy)
    }
    systemMode = true
    expanded = true
    progress = 1
    pods = Pods(name: ear.name, levels: ["左 97%", "右 97%", "盒 85%"])
    layout()
    podsButton.performClick(nil)
    settle()
    precondition(outputs.list.current == 2 && writes == 1 && outputs.preferred == ear.uid)
    shortcut(12)
    settle()
    precondition(writes == 1)
    outputs.clearNotice()
    layout()
    view.displayIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "route134.png"))
    outputs.request(speaker)
    settle()
    state.devices = [speaker]
    shortcut(12)
    settle()
    precondition(outputs.list.current == 2 && writes == 3)
    state = OutputList(devices: [speaker], current: 1)
    outputs.reconnect = { _ in nil }
    switchPods()
    settle()
    precondition(outputs.list.current == 1 && writes == 3)
    print(
      "Migration, click, hotkey, idempotence, returning to speaker, reconnect and unavailable passed"
    )
  }
}
