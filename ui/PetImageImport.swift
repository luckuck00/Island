import AppKit
import CoreImage
import ImageIO
import Vision

enum PetError: LocalizedError {
  case bad, mask, name
  var errorDescription: String? {
    switch self {
    case .bad: return "請選擇 32 MB 以下、可讀取的 PNG、JPEG 或 WebP 圖片。"
    case .mask: return "未能分離主體。可改用原圖或透明 PNG。"
    case .name: return "請輸入 1 到 80 個字的名稱。"
    }
  }
}
enum PetImage {
  static func read(_ url: URL, _ limit: Int = 1024) -> CGImage? {
    guard
      let info = try? url.resourceValues(forKeys: [
        .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]), info.isRegularFile == true, info.isSymbolicLink != true,
      (info.fileSize ?? Int.max) <= 32 * 1024 * 1024,
      let src = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(src),
      ["public.png", "public.jpeg", "org.webmproject.webp"].contains(type as String)
    else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      src, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: limit,
      ] as CFDictionary)
  }
  @available(macOS 14.0, *)
  static func cutout(_ source: CGImage) throws -> CGImage {
    let handler = VNImageRequestHandler(cgImage: source)
    let request = VNGenerateForegroundInstanceMaskRequest()
    try handler.perform([request])
    guard let result = request.results?.first, !result.allInstances.isEmpty else {
      throw PetError.mask
    }
    let mask = try result.generateMaskedImage(
      ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
    let ci = CIImage(cvPixelBuffer: mask)
    guard let image = CIContext().createCGImage(ci, from: ci.extent) else { throw PetError.mask }
    return image
  }
  static func fit(_ image: CGImage, _ scale: Double, _ dx: Double, _ dy: Double, _ size: Int = 512)
    -> CGImage
  {
    let c = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    let v = Double(size)
    let s = scale * v / Double(max(image.width, image.height))
    let w = s * Double(image.width)
    let h = s * Double(image.height)
    c.draw(image, in: CGRect(x: (v - w) / 2 + dx * v, y: (v - h) / 2 + dy * v, width: w, height: h))
    return c.makeImage()!
  }
  static func png(_ image: CGImage) throws -> Data {
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw PetError.bad }
    return data
  }
  // Three original, resolution-independent mascots. Coordinates use a 100-point square.
  static func mascot(_ index: Int) -> CGImage {
    let c = CGContext(
      data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: 5.12, y: 5.12)
    func color(_ n: Int) -> CGColor {
      CGColor(
        red: Double(n >> 16) / 255, green: Double((n >> 8) & 255) / 255,
        blue: Double(n & 255) / 255, alpha: 1)
    }
    let dark = 0x382534
    let cream = 0xFFF2DB
    let fur = [0xFFA952, 0xFFFAEF, 0xB57A58][index]
    func oval(
      _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: Int, _ stroke: Bool = false
    ) {
      let rect = CGRect(x: x, y: y, width: w, height: h)
      c.setFillColor(color(fill))
      c.fillEllipse(in: rect)
      if stroke {
        c.setStrokeColor(color(dark))
        c.setLineWidth(3.2)
        c.strokeEllipse(in: rect)
      }
    }
    c.setLineJoin(.round)
    c.setLineCap(.round)
    for x in [26.0, 74] {
      if index == 0 {
        let sign = x < 50 ? 1.0 : -1.0
        c.beginPath()
        c.move(to: .init(x: x - 14 * sign, y: 53))
        c.addLine(to: .init(x: x - 10 * sign, y: 88))
        c.addLine(to: .init(x: x + 17 * sign, y: 67))
        c.closePath()
        c.setStrokeColor(color(dark))
        c.setLineWidth(4)
        c.setFillColor(color(fur))
        c.drawPath(using: .fillStroke)
        oval(x - 6 - 2 * sign, 61, 12, 16, 0xFF8986)
      } else if index == 1 {
        oval(x - 7, 52, 19, 45, fur, true)
        oval(x - 2, 64, 9, 27, 0xFFACB3)
      } else {
        oval(x - 16, 56, 32, 30, fur, true)
        oval(x - 9, 62, 18, 17, 0x794B40)
      }
    }
    oval(21, 6, 58, 49, fur, true)
    oval(32, 8, 36, 32, cream)
    for x in [21.0, 58] { oval(x, 4, 21, 12, fur, true) }
    oval(9, 25, 82, 51, fur, true)
    if index == 0 { for x in [41.0, 50, 59] { oval(x - 2, 64, 4, 10, 0xD67231) } }
    oval(35, 30, 30, 18, cream)
    for x in [32.0, 68] {
      oval(x - 6, 39, 12, 6, 0xFF9281)
      oval(x - 4, 46, 8, 10, dark)
      oval(x - 2, 51, 2.8, 3, 0xFFFFFF)
    }
    oval(46, 41, 8, 5, dark)
    c.setLineWidth(2.2)
    c.setStrokeColor(color(dark))
    c.move(to: .init(x: 43, y: 38))
    c.addQuadCurve(to: .init(x: 50, y: 40), control: .init(x: 47, y: 34))
    c.addQuadCurve(to: .init(x: 57, y: 38), control: .init(x: 53, y: 34))
    c.strokePath()
    oval(46, 20, 9, 8, 0x3BBCA0, true)
    return c.makeImage()!
  }
}
struct Pet: Codable {
  var version = 1
  var id: String
  var name: String
  var favorite = false
  var groupID: String?
  var recent = 0.0
  var petdex: DexEntry?
  var sheetType: String?
}
final class PetLibrary {
  let root: URL
  let atlases = NSCache<NSString, PetAtlas>()
  var items = [Pet]()
  var groups = [PetFolder]()
  var groupError: Error?
  let cache = NSCache<NSString, NSImage>()
  init(_ base: URL) throws {
    root = base
    cache.countLimit = 32
    cache.totalCostLimit = 4 * 1024 * 1024
    atlases.countLimit = 2
    atlases.totalCostLimit = 7 * 1024 * 1024
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    do { try readFolders() } catch { groupError = error }
    if let ptr = pet_list(root.path) {
      defer { release_script(ptr) }
      let records =
        try JSONSerialization.jsonObject(with: Data(bytes: ptr, count: strlen(ptr))) as? [Any] ?? []
      items = records.compactMap { record in
        guard let data = try? JSONSerialization.data(withJSONObject: record) else { return nil }
        return try? JSONDecoder().decode(Pet.self, from: data)
      }
    }
    for (i, id) in ["miso", "mochi", "cocoa"].enumerated()
    where !items.contains(where: { $0.id == id }) {
      try add(Pet(id: id, name: ["橘子", "麻糬", "可可"][i]), PetImage.mascot(i))
    }
  }
  func folder(_ p: Pet) -> URL { root.appendingPathComponent(p.id, isDirectory: true) }
  func save(_ p: Pet) throws {
    let data = try JSONEncoder().encode(p)
    guard pet_valid(String(decoding: data, as: UTF8.self)) else { throw PetError.name }
    try data.write(to: folder(p).appendingPathComponent("pet.json"), options: .atomic)
    if let i = items.firstIndex(where: { $0.id == p.id }) { items[i] = p } else { items.append(p) }
  }
  func add(_ p: Pet, _ cg: CGImage, sheet: Data? = nil) throws {
    let dir = folder(p)
    guard pet_valid(String(decoding: try JSONEncoder().encode(p), as: UTF8.self)) else {
      throw PetError.name
    }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    do {
      if let sheet = sheet, let ext = p.sheetType {
        try sheet.write(to: dir.appendingPathComponent("spritesheet." + ext), options: .atomic)
      }
      try PetImage.png(cg).write(to: dir.appendingPathComponent("idle.png"), options: .atomic)
      try PetImage.png(PetImage.fit(cg, 1, 0, 0, 96)).write(
        to: dir.appendingPathComponent("thumbnail.png"), options: .atomic)
      try save(p)
    } catch {
      try? FileManager.default.removeItem(at: dir)
      throw error
    }
  }
  func image(_ p: Pet, small: Bool = false, limit: Int = 256) -> NSImage? {
    let key = (p.id + (small ? "-thumb" : "-image-" + String(limit))) as NSString
    if let img = cache.object(forKey: key) { return img }
    guard
      let cg = PetImage.read(
        folder(p).appendingPathComponent(small ? "thumbnail.png" : "idle.png"), small ? 96 : limit)
    else { return nil }
    let img = NSImage(cgImage: cg, size: .init(width: cg.width, height: cg.height))
    cache.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height)
    return img
  }
}
