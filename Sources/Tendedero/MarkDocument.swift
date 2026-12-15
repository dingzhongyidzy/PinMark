import AppKit
import CryptoKit

/// The public PNG is always a flattened rendering. Never put the original
/// screenshot, paths or editable data inside an image sent to another app.
struct MarkDocument: Codable {
  let basePNG: Data
  let size: CGSize
  let strokes: [Stroke]
  var image: CGImage? {
    guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
      strokes.allSatisfy({
        !$0.points.isEmpty && $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
      }),
      let src = CGImageSourceCreateWithData(basePNG as CFData, nil)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
  }
}

struct MarkSave {
  let preview: Data
  let document: MarkDocument
}

/// Key by path and preview content so that external edits never get an
/// unrelated set of annotations. Publish the preview only after its companion
/// document is durable. An interrupted write leaves the old pair readable.
struct MarkStore {
  let directory: URL
  static let local = MarkStore(
    directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("PinMark/Edits", isDirectory: true))
  private func archive(_ url: URL, _ data: Data) -> URL {
    var digest = SHA256()
    digest.update(data: Data(url.standardizedFileURL.path.utf8))
    digest.update(data: data)
    let key = digest.finalize().map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent(key + ".pinmark")
  }
  func load(_ url: URL) -> MarkDocument? {
    guard let png = try? Data(contentsOf: url, options: .mappedIfSafe),
      let bytes = try? Data(contentsOf: archive(url, png), options: .mappedIfSafe)
    else { return nil }
    return try? PropertyListDecoder().decode(MarkDocument.self, from: bytes)
  }
  func write(_ edit: MarkSave, to url: URL, replacing: Bool) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    var previous: URL?
    if replacing {
      let key = archive(url, try Data(contentsOf: url, options: .mappedIfSafe))
      guard fm.fileExists(atPath: key.path) else { throw CocoaError(.fileWriteFileExists) }
      previous = key
    }
    let next = archive(url, edit.preview)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let bytes = try encoder.encode(edit.document)
    try bytes.write(to: next, options: .atomic)
    do {
      try edit.preview.write(to: url, options: replacing ? .atomic : .withoutOverwriting)
    } catch {
      if previous != next { try? fm.removeItem(at: next) }
      throw error
    }
    if let previous, previous != next { try? fm.removeItem(at: previous) }
  }
}
