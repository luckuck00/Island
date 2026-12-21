import AppKit
import ImageIO

enum DexError: LocalizedError {
  case badURL, missing, network, oversized, format
  var errorDescription: String? {
    switch self {
    case .badURL: return "請貼上 https://petdex.dev/pets/ 開頭的角色網址。"
    case .missing: return "清單中找不到此角色，或圖集版本尚未支援。"
    case .network: return "無法連上 Petdex，請確認網路後重試。"
    case .oversized: return "下載檔案超過 16 MB，已停止匯入。"
    case .format: return "圖集無法解碼，或尺寸不符合 8 × 9、8 × 11 規格。"
    }
  }
}
struct DexEntry: Codable {
  let slug: String, name: String, version: Int, asset: String, author: String
  static func slug(_ link: String) throws -> String {
    guard !link.utf8.contains(0), let p = petdex_entry(link, nil, 0) else { throw DexError.badURL }
    defer { release_script(p) }
    return String(cString: p)
  }
  static func lookup(_ link: String, _ catalog: Data) throws -> DexEntry {
    guard !catalog.isEmpty,
      let p = catalog.withUnsafeBytes({
        petdex_entry(link, $0.bindMemory(to: UInt8.self).baseAddress, UInt($0.count))
      })
    else { throw DexError.missing }
    defer { release_script(p) }
    return try JSONDecoder().decode(Self.self, from: Data(bytes: p, count: strlen(p)))
  }
}

// A separate ephemeral session per request, no cookies, allow only the official catalog redirect.
final class DexFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let maxSize = 16 * 1024 * 1024
  private var data = Data(), error: Error?
  private let completion: (Result<Data, Error>) -> Void
  private var task: URLSessionDataTask?
  init(_ url: URL, _ completion: @escaping (Result<Data, Error>) -> Void) {
    self.completion = completion
    super.init()
    let cfg = URLSessionConfiguration.ephemeral
    cfg.httpCookieStorage = nil
    cfg.urlCache = nil
    cfg.timeoutIntervalForRequest = 18
    cfg.timeoutIntervalForResource = 45
    let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    task = session.dataTask(with: url)
    task?.resume()
    session.finishTasksAndInvalidate()
  }
  func cancel() { task?.cancel() }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard task.originalRequest?.url?.absoluteString == "https://petdex.dev/api/manifest",
      let u = request.url, u.scheme == "https", u.host == "assets.petdex.dev", u.port == nil,
      u.user == nil, u.password == nil,
      u.path.hasPrefix("/manifests/"), u.path.hasSuffix(".json")
    else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }
  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    if (response as? HTTPURLResponse)?.statusCode != 200 { error = DexError.network }
    if response.expectedContentLength > maxSize { error = DexError.oversized }
    completionHandler(error == nil ? .allow : .cancel)
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
    guard data.count + chunk.count <= maxSize else {
      error = DexError.oversized
      dataTask.cancel()
      return
    }
    data.append(chunk)
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError err: Error?) {
    if let error = error ?? err { completion(.failure(error)) } else { completion(.success(data)) }
  }
}

final class PetAtlas {
  // Petdex canonical row order. Timings in milliseconds, including the last hold.
  static let labels = ["待機", "向右跑", "向左跑", "揮手", "跳躍", "失落", "等待", "奔跑", "檢查"]
  static let times = [
    [280, 110, 110, 140, 140, 320], [120, 120, 120, 120, 120, 120, 120, 220],
    [120, 120, 120, 120, 120, 120, 120, 220], [140, 140, 140, 280], [140, 140, 140, 140, 280],
    [140, 140, 140, 140, 140, 140, 140, 240], [150, 150, 150, 150, 150, 260],
    [120, 120, 120, 120, 120, 220], [150, 150, 150, 150, 150, 280],
  ]
  let image: CGImage, ext: String
  let width: Int, height: Int
  private var frames = [Int: [CGImage]]()
  init(data: Data, version: Int, limit: Int = 256) throws {
    guard data.count <= 16 * 1024 * 1024, version == 1 || version == 2,
      let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) == 1,
      let kind = CGImageSourceGetType(src) as String?,
      ["public.png", "org.webmproject.webp"].contains(kind),
      let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      let w = meta[kCGImagePropertyPixelWidth] as? Int,
      let h = meta[kCGImagePropertyPixelHeight] as? Int,
      w >= 128, w <= 3072, h >= 144, h <= 4576, w % 8 == 0, h % 9 == 0 || h % 11 == 0, limit > 0
    else { throw DexError.format }
    ext = kind == "public.png" ? "png" : "webp"
    let rows = h % 9 != 0 ? 11 : (h % 11 != 0 ? 9 : (version == 1 ? 9 : 11))
    let scale = min(1, Double(limit) / Double(max(w / 8, h / rows)))
    width = max(1, Int((Double(w / 8) * scale).rounded()))
    height = max(1, Int((Double(h / rows) * scale).rounded()))
    // Align every cell to a whole pixel. Do not let cropped frames retain ImageIO's source buffer.
    let tw = width * 8, th = height * rows
    guard let decoded = CGImageSourceCreateThumbnailAtIndex(src, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceShouldCache: false,
      kCGImageSourceThumbnailMaxPixelSize: max(tw, th)
    ] as CFDictionary),
      let ctx = CGContext(data: nil, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw DexError.format }
    ctx.interpolationQuality = .high
    ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: tw, height: th))
    guard let rendered = ctx.makeImage() else { throw DexError.format }
    image = rendered
  }
  var cost: Int { image.bytesPerRow * image.height }
  func row(_ index: Int) -> [CGImage] {
    if let r = frames[index] { return r }
    let r = Self.times[index].indices.compactMap { col in
      image.cropping(to: CGRect(x: col * width, y: index * height, width: width, height: height))
    }
    if index == 0 { frames[index] = r }
    return r
  }
}
extension PetLibrary {
  func atlas(_ p: Pet, limit: Int = 256) -> PetAtlas? {
    guard let source = p.petdex, let ext = p.sheetType, ["png", "webp"].contains(ext) else {
      return nil
    }
    let key = (p.id + "-" + String(limit)) as NSString
    if let cached = atlases.object(forKey: key) { return cached }
    let url = folder(p).appendingPathComponent("spritesheet." + ext)
    guard
      let m = try? url.resourceValues(forKeys: [
        .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]), m.isRegularFile == true, m.isSymbolicLink != true,
      (m.fileSize ?? Int.max) <= 16 * 1024 * 1024,
      let bytes = try? Data(contentsOf: url),
      let result = try? PetAtlas(data: bytes, version: source.version, limit: limit)
    else { return nil }
    if limit <= 96 { atlases.setObject(result, forKey: key, cost: result.cost) }
    return result
  }
  func install(_ entry: DexEntry, _ data: Data, _ atlas: PetAtlas) throws -> Pet {
    if let existing = items.first(where: { $0.petdex?.slug == entry.slug }),
      self.atlas(existing) != nil
    {
      return existing
    }
    guard let first = atlas.row(0).first else { throw DexError.format }
    let pet = Pet(
      id: UUID().uuidString, name: entry.name, recent: Date().timeIntervalSince1970, petdex: entry,
      sheetType: atlas.ext)
    try add(pet, first, sheet: data)
    return pet
  }
}
