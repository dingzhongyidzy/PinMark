import AVFoundation
import AppKit
import ScreenCaptureKit

@MainActor
final class ScreenRecorder: NSObject, SCStreamDelegate {
  enum Phase: Equatable { case idle, starting, recording, finishing }
  private(set) var phase: Phase = .idle { didSet { onChange?() } }
  private var stream: SCStream?
  private var output: AnyObject?
  private var file: URL?
  private var pendingStop = false
  private(set) var discarding = false
  private var timer: Timer?
  private var startTime: TimeInterval?
  private var timeout: Task<Void, Never>?
  var onChange: (() -> Void)?
  var onSaved: ((URL) -> Void)?
  var onFailure: ((String) -> Void)?
  var elapsed: String {
    guard let startTime else { return "00:00" }
    let seconds = max(0, Int(ProcessInfo.processInfo.systemUptime - startTime))
    return String(format: "%02d:%02d", seconds / 60, seconds % 60)
  }

  @available(macOS 15.0, *)
  func toggle(region: RecordingRegion? = nil) {
    guard phase == .idle else {
      stop()
      return
    }
    let current =
      LinePanel.screenUnderPointer()?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
      as? CGDirectDisplayID
    guard let id = region?.displayID ?? current
    else {
      onFailure?(pm("没有找到可录制的屏幕。", "No display available."))
      return
    }
    phase = .starting
    Task {
      do {
        // ScreenCaptureKit asks for access only after a user action.
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        guard !pendingStop else {
          finish()
          return
        }
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          finish(error: pm("屏幕已断开，请重试。", "Display disconnected. Try again."))
          return
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        if let region, region.screenFrame.size != filter.contentRect.size {
          finish(error: pm("屏幕尺寸已变，请重新框选。", "Display changed. Select the area again."))
          return
        }
        try await start(
          filter: filter, folder: Inbox.folder.appendingPathComponent("录屏", isDirectory: true),
          area: region?.sourceRect)
      } catch {
        finish(error: message(error))
      }
    }
  }

  @available(macOS 15.0, *)
  func start(filter: SCContentFilter, folder: URL, area: CGRect? = nil) async throws {
    if phase == .idle { phase = .starting }
    let config = SCStreamConfiguration()
    let pixels = CGFloat(filter.pointPixelScale)
    if let area {
      guard CGRect(origin: .zero, size: filter.contentRect.size).contains(area), !area.isEmpty
      else {
        finish(error: pm("区域超出屏幕，请重新框选。", "Please select an area inside the display."))
        return
      }
      config.sourceRect = area
    }
    let size = area?.size ?? filter.contentRect.size
    let scale = min(pixels, 3840 / max(1, max(size.width, size.height)))
    config.width = max(2, Int(size.width * scale) / 2 * 2)
    config.height = max(2, Int(size.height * scale) / 2 * 2)
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.showsCursor = true
    config.capturesAudio = false
    config.captureMicrophone = false
    config.streamName = "PinMark"
    let source = SCStream(filter: filter, configuration: config, delegate: self)
    let filename =
      "PinMark-" + Date.now.formatted(.iso8601).replacingOccurrences(of: ":", with: "-") + "-"
      + UUID().uuidString.prefix(6) + ".mp4"
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("." + filename)
    let settings = SCRecordingOutputConfiguration()
    settings.outputURL = url
    settings.outputFileType = .mp4
    settings.videoCodecType = .h264
    let recording = SCRecordingOutput(configuration: settings, delegate: self)
    try source.addRecordingOutput(recording)
    stream = source
    output = recording
    file = url
    try await source.startCapture()
    if pendingStop && stream === source { stopStream(source) }
  }

  func cancel() {
    guard phase == .starting || phase == .recording else { return }
    discarding = true
    stop()
  }

  func stop() {
    switch phase {
    case .idle, .finishing: break
    case .starting: pendingStop = true
    case .recording:
      if let stream { stopStream(stream) }
    }
  }

  private func stopStream(_ source: SCStream) {
    guard phase != .finishing else { return }
    phase = .finishing
    waitForFile()
    Task {
      do { try await source.stopCapture() } catch {
        guard source === stream else { return }
        // The system stop button can race with this stop request.
        waitForFile(detail: message(error))
      }
    }
  }

  private func waitForFile(detail: String? = nil) {
    timeout?.cancel()
    timeout = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 15_000_000_000)
      guard !Task.isCancelled, let self, phase != .idle else { return }
      finish(
        error: detail
          ?? pm("等待视频写入超时，请检查录屏文件。", "Timed out waiting for the recording. Check the file."))
    }
  }

  private func message(_ error: Error) -> String {
    if !CGPreflightScreenCaptureAccess() {
      return pm(
        "请在「系统设置 → 隐私与安全性 → 屏幕与系统录音」中允许 PinMark 录制屏幕，然后按系统提示重新打开应用。",
        "Allow PinMark in System Settings → Privacy & Security → Screen & System Audio Recording. Reopen if prompted."
      )
    }
    return error.localizedDescription
  }

  private func finish(error: String? = nil) {
    guard phase != .idle else { return }
    let saved = file
    if error != nil, let source = stream { source.stopCapture(completionHandler: nil) }
    timer?.invalidate()
    timer = nil
    startTime = nil
    timeout?.cancel()
    timeout = nil
    stream = nil
    output = nil
    file = nil
    pendingStop = false
    let discard = discarding
    discarding = false
    if discard {
      if let saved, FileManager.default.fileExists(atPath: saved.path) {
        do { try FileManager.default.removeItem(at: saved) } catch {
          onFailure?(pm("临时文件未能删除。", "Unable to remove the temporary file.") + "\n" + saved.path)
        }
      }
    } else if let error {
      var detail = error
      if let saved, FileManager.default.fileExists(atPath: saved.path) {
        detail += "\n" + saved.path
      }
      onFailure?(detail)
    } else if let saved {
      // Make the movie visible only after ScreenCaptureKit closes it.
      let final = saved.deletingLastPathComponent().appendingPathComponent(
        String(saved.lastPathComponent.dropFirst()))
      do {
        try FileManager.default.moveItem(at: saved, to: final)
        onSaved?(final)
      } catch { onFailure?(error.localizedDescription + "\n" + saved.path) }
    }
    phase = .idle
  }

  nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
    Task { @MainActor in
      guard self.stream === stream else { return }
      phase = .finishing
      waitForFile(detail: message(error))
    }
  }
}

@available(macOS 15.0, *)
extension ScreenRecorder: SCRecordingOutputDelegate {
  nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    Task { @MainActor [self] in
      guard output === recordingOutput, phase == .starting else { return }
      startTime = ProcessInfo.processInfo.systemUptime
      phase = .recording
      let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.onChange?() }
      }
      timer = clock
      RunLoop.main.add(clock, forMode: .common)
      if pendingStop { stop() }
    }
  }

  nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    Task { @MainActor in
      guard output === recordingOutput else { return }
      finish()
    }
  }

  nonisolated func recordingOutput(
    _ recordingOutput: SCRecordingOutput, didFailWithError error: Error
  ) {
    Task { @MainActor in
      guard output === recordingOutput else { return }
      finish(error: message(error))
    }
  }
}
