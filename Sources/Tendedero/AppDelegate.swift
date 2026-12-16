import AppKit
import Carbon
import Combine
import Quartz
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let line: Line
    init(line: Line) {
        self.line = line
        super.init()
    }
    override convenience init() { self.init(line: Line()) }
    // ScreenshotWatcher scans just the top-level folder. A saved annotation
    // must never appear as a second fresh capture.
    var markStore = MarkStore.local
    var markedFolder = Inbox.defaultFolder.appendingPathComponent("标注", isDirectory: true)
    private(set) var editors: [UUID:MarkPanel] = [:]
    private var panel: LinePanel!
    private var statusItem: NSStatusItem!
    private var watcher: ScreenshotWatcher!
    /// In inbox mode, a second watcher on the Desktop. If a macOS version
    /// ignores the screenshot settings (macOS 27 renamed one), captures keep
    /// landing on the Desktop, and they still hang on the line.
    /// Folders chosen in "Also watch folders", like the one another
    /// screenshot app saves to.
    private var folderWatchers: [ScreenshotWatcher] = []
    private var clipboardWatcher: ClipboardWatcher!
    private var noteWatcher: NoteWatcher!
    private var signalSources: [DispatchSourceSignal] = []
    private var hotKey: HotKey?
    /// ⌃⌥F searches the line. Fixed, apart from the shortcut that shows it.
    private var searchHotKey: HotKey?
    private var searchBar: SearchBar!
    private let zoom = Zoom()
    private var cancellables = Set<AnyCancellable>()
    private var mouseTimer: Timer?
    private let recorder = ScreenRecorder()
    private let regionPicker = RegionPicker()
    private var waitingForMovie = false
    private var requestedScreenAccess = false
    private var recordingTapEnabled: Bool { !UserDefaults.standard.bool(forKey: "disableRecordingTap") }
    private lazy var recordingShortcut = RecordingShortcut { [weak self] action in
        guard let self, self.recordingTapEnabled, Inbox.wasOffered, NSApp.modalWindow == nil,
              !ShortcutRecorder.shared.isListening, #available(macOS 15.0, *) else { return }
        switch action {
        case .toggle: self.toggleRegionRecording()
        case .cancel:
            if self.regionPicker.isSelecting { self.regionPicker.close() }
            else { self.recorder.cancel() }
        }
    }

    /// Whether the panel is ordered in. It can be in and still tucked away
    /// above the top edge, like an auto-hiding Dock.
    private var isPresent = false
    /// Whether the line has slid down into view.
    private var isRevealed = false
    /// Opened on purpose with the shortcut or the menu: it stays down until
    /// the cursor has visited it and left, or the shortcut is pressed again.
    private var pinned = false
    /// A new screenshot shows itself for a moment, then tucks away.
    private var peekUntil = Date.distantPast
    private var hotZoneSince: Date?
    /// Where the pointer settled in the reveal area. Moving off it starts the
    /// wait again, so passing through on the way to a tab does not count.
    private var hotZoneAnchor: NSPoint?
    /// Handle screenshots is on, but its folder could not be used at launch.
    private var inboxUnavailable = false
    /// When the line, while down, last looked for Mission Control.
    private var missionControlCheckedAt = Date.distantPast
    /// After a click in the menu bar the line stays up there hidden until the
    /// pointer leaves the menu bar, so it does not come back over a menu.
    private var menuBarSuppressed = false
    private var clickMonitors: [Any] = []
    private var awaySince: Date?
    /// Whether the line should be up, if nothing prevents it. A full screen
    /// app on that screen does: the line waits until you leave full screen.
    private var wanted = false
    /// Set when you open the line on purpose, so it stays up while empty.
    private var keepOpen = false
    /// Opened on purpose with the shortcut or the menu, which counts over a
    /// full screen app too, until the line tucks away.
    private var openedOnPurpose = false

    // What brings the line down, from the menu bar's "Bring the line down".
    // Out of the box, the first two are on and the third off.

    /// Resting the pointer in the menu bar. Off, only the shortcut and the
    /// menu open it.
    static var opensFromMenuBar: Bool {
        get { !UserDefaults.standard.bool(forKey: "menuBarRevealOff") }
        set { UserDefaults.standard.set(!newValue, forKey: "menuBarRevealOff") }
    }

    /// Something new hanging shows itself for a moment. Off, it hangs
    /// quietly and waits for you to bring the line down.
    static var peeksAtNew: Bool {
        get { !UserDefaults.standard.bool(forKey: "quietHang") }
        set { UserDefaults.standard.set(!newValue, forKey: "quietHang") }
    }

    func setUpLinePanel() {
        let host = NSHostingView(rootView: LineView(line: line))
        host.sizingOptions = []
        panel = LinePanel(content: host)
        panel.placeOnScreen()
        updateCapacity()

        RevealPreview.shared.geometry = { [weak self] area, screen, leavingOutNotch in
            (Self.menuBarBand(of: screen), self?.revealRects(area, on: screen, leavingOutNotch: leavingOutNotch) ?? [])
        }

        line.onHold = { [weak self] id in self?.hold(id) }
        line.onHangBack = { [weak self] id in
            if let editor = self?.editors[id] { editor.presentMark() }
            else { Held.hangBack(id) }
        }
        line.onMark = { [weak self] id in
            guard let self, let item = self.line.items.first(where: { $0.id == id && !$0.held }),
                  CaptureMode.current().edits || item.url.deletingLastPathComponent().standardizedFileURL.path == self.markedFolder.standardizedFileURL.path else { return false }
            return self.openEditor(id, url:item.url, from:nil)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpLinePanel()
        // Before the first-launch offer, which marks the install as used.
        Inbox.settle()
        if Inbox.isEnabled {
            do {
                try Inbox.apply()
            } catch {
                // The folder may be on a drive that is not there yet. Left
                // off for this session only; the next launch tries again.
                Inbox.restore()
                inboxUnavailable = true
                DispatchQueue.main.async { [weak self] in self?.showScreenshotFolderError(error) }
            }
        }
        restoreSettingsOnTermination()
        if Inbox.wasOffered { startWatcher() }
        clipboardWatcher = ClipboardWatcher { [weak self] url in self?.hangCapture(url) }
        if ClipboardWatcher.isEnabled { clipboardWatcher.start() }
        // A note edited elsewhere shows its new words; one deleted leaves the line.
        noteWatcher = NoteWatcher { [weak self] in
            self?.line.prune()
            self?.line.refreshEdited()
        }
        noteWatcher.start()

        registerShortcut()
        searchBar = SearchBar(line: line)
        searchBar.onReturn = { [weak self] in self?.copyFirstMatch() }
        searchBar.onEnd = { [weak self] in self?.endSearch(tuckAway: true) }
        registerSearchShortcut()

        setUpStatusItem()
        setUpRecording()
        watchMenuBarClicks()
        watchPutBackKey()

        // Hang on Tendedero, in the menu of images in Finder and other apps.
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        Markup.shared.onSaved = { [weak self] url in self?.line.reloadThumbnail(for: url) }
        Share.shared.clearAll()
        Trim.shared.onSaved = { [weak self] url in self?.line.reloadThumbnail(for: url) }
        panel.onScroll = { [weak self] event in
            // Sideways on a trackpad, or the wheel of a mouse.
            let delta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX : event.scrollingDeltaY
            self?.line.scroll(by: event.hasPreciseScrollingDeltas ? delta : delta * 12)
        }
        line.onFall = { [weak self] item in self?.fall(item) }
        line.onUndoableAction = { [weak self] in self?.keepUndoAtPointer() }

        line.$items
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.itemsChanged() }
            .store(in: &cancellables)
        // Photos kept from last time show themselves for a moment.
        if line.liveCount > 0 { wanted = true; refresh() }

        // Entering or leaving full screen switches Space. Check again once the
        // switch animation has settled.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // Opened on purpose counts for the Space it was opened on.
                    if name == NSWorkspace.activeSpaceDidChangeNotification { self?.openedOnPurpose = false }
                    self?.refresh()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self?.refresh()
                        self?.keepOnActiveSpace()
                    }
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.regionPicker.isSelecting == true { self?.regionPicker.close() }
                self?.panel.placeOnScreen()
                self?.updateCapacity()
            }
        }

        if !Inbox.wasOffered {
            DispatchQueue.main.async { [weak self] in self?.offerInbox() }
        } else if CommandLine.arguments.contains("-request-recording-access") {
            DispatchQueue.main.async { [weak self] in _ = self?.ensureRecordingAccess() }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.phase != .idle else { return .terminateNow }
        waitingForMovie = true
        recorder.stop()
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        recordingShortcut.setEnabled(false)
        if Inbox.isEnabled { Inbox.restore() }
        Share.shared.clearAll()
    }

    // MARK: Inbox mode

    private func startWatcher() {
        watcher?.stop()
        watcher = ScreenshotWatcher(
            onNew: { [weak self] url in self?.hangCapture(url, screenshot: true) },
            onChange: { [weak self] in self?.line.prune(); self?.line.refreshEdited() })
        watcher.start()
        folderWatchers.forEach { $0.stop() }
        folderWatchers = []
        // A folder may also be watched for screenshots, like the Desktop; an
        // image both report hangs once.
        for folder in Self.extraFolders {
            let extra = ScreenshotWatcher(
                folder: folder, anyImage: true,
                onNew: { [weak self] url in self?.hangCapture(url) },
                onChange: { [weak self] in self?.line.prune(); self?.line.refreshEdited() })
            extra.start()
            folderWatchers.append(extra)
        }
        // Copied images are saved in Tendedero's hidden folder, which is not
        // watched once screenshots go elsewhere. It is watched for what leaves
        // it, so a copied image deleted by hand leaves the line too; what
        // arrives there was already hung from the clipboard.
        let watched = ([watcher.folder] + Self.extraFolders).map { $0.standardizedFileURL.path }
        if !watched.contains(Inbox.privateFolder.standardizedFileURL.path) {
            // There before the first copy, so there is a folder to watch.
            try? FileManager.default.createDirectory(at: Inbox.privateFolder, withIntermediateDirectories: true)
            let copies = ScreenshotWatcher(
                folder: Inbox.privateFolder, anyImage: true,
                onNew: { _ in },
                onChange: { [weak self] in self?.line.prune() })
            copies.start()
            folderWatchers.append(copies)
        }
    }

    /// Up to three folders: enough for another screenshot app or an export
    /// folder, few enough that screenshots still have room on the line.
    static let maxExtraFolders = 3

    /// The folders from "Also watch folders" that still exist. New images in
    /// them hang like screenshots; taking one down leaves the file there.
    static var extraFolders: [URL] {
        get {
            let paths = UserDefaults.standard.stringArray(forKey: "extraFolders") ?? []
            return paths.compactMap { path in
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        set { UserDefaults.standard.set(newValue.map(\.path), forKey: "extraFolders") }
    }

    /// Each new screenshot goes to the clipboard as it hangs.
    static var copiesScreenshots: Bool {
        get { UserDefaults.standard.bool(forKey: "copyScreenshots") }
        set { UserDefaults.standard.set(newValue, forKey: "copyScreenshots") }
    }

    private func chooseExtraFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Watch")
        panel.message = L("New images saved to this folder will hang on the line.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, Self.extraFolders.count < Self.maxExtraFolders,
              !Self.extraFolders.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) else { return }
        Self.extraFolders.append(url)
        startWatcher()
    }

    private func setInbox(_ on: Bool) {
        if on {
            do {
                try Inbox.apply()
            } catch {
                showScreenshotFolderError(error)
                return
            }
        } else {
            Inbox.restore()
        }
        Inbox.isEnabled = on
        inboxUnavailable = false
        startWatcher()
    }

    private func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = Inbox.folder
        panel.message = L("Screenshots saved in a folder you choose stay there when you take them off the line.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setScreenshotFolder(url)
    }

    private func setScreenshotFolder(_ url: URL?) {
        do {
            try Inbox.selectFolder(url)
            if Inbox.isEnabled { startWatcher() }
        } catch {
            showScreenshotFolderError(error)
        }
    }

    private func showScreenshotFolderError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L("Could not use the screenshot folder")
        alert.informativeText = L("Choose a writable folder and try again.") + "\n\n" + error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func offerInbox() {
        showModes(first: true)
    }

    private func showModes(first: Bool = false) {
        let previous = CaptureMode.current()
        guard let (mode, instant) = ModeDialog.choose(first: first) else {
            if first { NSApp.terminate(nil) }
            return
        }
        if first || mode != previous || !mode.floats { mode.apply() }
        if first {
            Inbox.wasOffered = true
            setInbox(instant)
            if watcher == nil { startWatcher() }
        }
        NSApp.deactivate()
    }

    private func showCredits() {
        let alert = NSAlert()
        alert.messageText = pm("关于 PinMark","About PinMark")
        alert.informativeText = pm(
            "PinMark 是基于 Alejandro Buján 的 Tendedero 2.2.0 独立开发的版本，沿用原作的晾衣绳、拖放和本机文字搜索。打开「更多晾衣绳选项」可探索原有功能。\n\n想调整习惯？点「复制给 Codex」，粘贴后补上你希望截图时发生的事。也可以随时从菜单栏更改。",
            "PinMark is an independent adaptation of Tendedero 2.2.0 by Alejandro Buján. Explore the original line, drag and drop, and local search under More line options.\n\nCopy the instructions for Codex, paste them into your chat, and describe what you want after each capture. You can also change your choice in the menu bar.")
        alert.addButton(withTitle:pm("完成","Done"))
        alert.addButton(withTitle:pm("查看原作","Original project"))
        alert.addButton(withTitle:pm("复制给 Codex","Copy for Codex"))
        NSApp.activate(ignoringOtherApps:true)
        switch alert.runModal() {
        case .alertSecondButtonReturn: NSWorkspace.shared.open(CaptureMode.upstream)
        case .alertThirdButtonReturn:
            let text = pm("帮我调整 PinMark。先问我截图之后最想做什么，再按用途选择并验证设置，告诉我 Tendedero 原作者与更多选项。","Ask what I usually do with a screenshot, configure PinMark and verify the change. Credit the original Tendedero author and mention other options.")
                + "\n" + (Bundle.main.executableURL?.path ?? "PinMark") + "  (--list-modes / --set-mode <mode> / --mode)"
            let pb = NSPasteboard.general
            pb.clearContents()
            let item = NSPasteboardItem()
            item.setString(text,forType:.string)
            item.setData(Data(),forType:selfCopyType)
            pb.writeObjects([item])
        default: break
        }
    }

    // MARK: Hang what you copy

    private func refreshClipboardWatcher() {
        if ClipboardWatcher.isEnabled { clipboardWatcher.start() } else { clipboardWatcher.stop() }
        updateStatusIcon()
    }

    /// Quitting from the menu or logging out runs applicationWillTerminate.
    /// A plain kill does not, so settings are also restored on those signals.
    private func restoreSettingsOnTermination() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                NSApp.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    // MARK: Showing and hiding

    /// An empty line goes away, unless it was opened on purpose.
    private func itemsChanged() {
        updateStatusIcon()
        Held.forget(except: Set(line.items.filter { !$0.falling && $0.held }.map(\.id)))
        guard line.liveCount == 0, !keepOpen, undoAnchor == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.line.liveCount == 0, !self.keepOpen, self.undoAnchor == nil else { return }
            self.wanted = false
            self.refresh()
        }
    }

    /// The line comes down on that screen for a moment, then tucks away.
    /// Without a screen, it uses the one under the pointer.
    private func comeDown(on screen: NSScreen?) {
        panel.placeOnScreen(screen)
        updateCapacity()
        wanted = true
        refresh()
        if Self.peeksAtNew { reveal(peekFor: 2.5) }
    }

    // MARK: The capture flying to the line

    /// A new screenshot lifts off from where it was taken and flies to its
    /// place on the line. Without a known capture area it simply drops in.
    func hangCapture(_ url: URL, screenshot: Bool = false) {
        // Several watchers may report a file we just saved. Keep ignoring
        // that same file after either a move or a copy.
        guard !line.isDesktopSave(url) else { return }
        // Already hanging: a photo put back with ⌘Z comes out of the Trash
        // into the folder, and the watcher sees it arrive. It must not pull
        // the line over to the screen it was first taken on.
        guard !line.items.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL && !$0.falling })
        else { return }
        let from = captureRect(of: url)
        let screen = from.flatMap { from in
            NSScreen.screens.first { NSMouseInRect(CGPoint(x: from.midX, y: from.midY), $0.frame, false) }
        }
        // The existing history and OCR still see the file. Bypass both the
        // reveal and the flight, and never use a thumbnail for editing.
        if screenshot { UserDefaults.standard.synchronize() }
        let mode = CaptureMode.current()
        if screenshot, mode.floats, !isRecording(url),
           (from != nil || ScreenshotWatcher.isScreenCapture(url) ||
            (Inbox.isEnabled && Inbox.isTemporaryFile(url))),
           let id = line.hang(url, quietly:true) {
            wanted = true
            refresh()
            if Self.copiesScreenshots { line.copy(id) }
            if mode == .pin {
                line.setHeld(id,true)
                Held.show(id, url: url, line: line) { [weak self] id, frame in
                    self?.hangBack(id, from: frame, explicit: true)
                }
                if !Held.heldIDs.contains(id) {
                    line.setHeld(id,false)
                    line.land(id)
                    comeDown(on:screen)
                }
            } else if !openEditor(id, url:url, from:from, focus: !Self.copiesScreenshots, initialTool:mode == .text ? .text : .rectangle) {
                comeDown(on:screen)
            }
            return
        }
        if screenshot, !Self.peeksAtNew, !isRecording(url) {
            guard let id = line.hang(url, quietly:true) else { return }
            wanted = true
            refresh()
            if Self.copiesScreenshots { line.copy(id) }
            return
        }
        // Every capture brings the line down before it hangs, on the screen it
        // was taken on. On a full line the oldest photo then falls in view as
        // the new one flies in.
        comeDown(on: screen)
        // A screenshot macOS took already played its shutter, so it hangs
        // without a chime of its own. Copied images and watched folders,
        // which come with no sound, keep it.
        guard let id = line.hang(url, quietly: from != nil, flying: from != nil) else {
            // Nothing hung after all, so an empty line goes away again.
            itemsChanged()
            return
        }
        // Recordings hang from the same folder, but the option is for screenshots.
        if screenshot, Self.copiesScreenshots, !isRecording(url) { line.copy(id) }
        guard let from else { return }
        // Let the line come down and lay out before measuring the landing spot.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.fly(id, from: from)
        }
    }

    private func fly(_ id: UUID, from: CGRect) {
        guard isPresent, isRevealed, !Self.reducesMotion, CaptureFlight.flightsInProgress < 2,
              let screen = panel.screen,
              let to = cardFrame(for: id),
              let item = line.items.first(where: { $0.id == id && !$0.held }) else {
            line.land(id)
            return
        }
        // Sharp enough while it starts out at the captured size, which a
        // full Retina screen would otherwise take at full resolution.
        let pixels = Int(max(from.width, from.height) * screen.backingScaleFactor)
        guard let image = makeThumbnail(item.url, maxPixels: min(1500, max(400, pixels)))?
            .cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            line.land(id)
            return
        }
        CaptureFlight.fly(image: image, from: from, to: to, tilt: CGFloat(item.tilt), on: screen) { [weak self] in
            self?.line.land(id)
        }
    }

    /// A discarded card falls over the whole screen, from where it hangs.
    /// Reduce motion in Accessibility settings: photos land and leave
    /// without flying across the screen or falling down it.
    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func fall(_ item: Pegged) {
        guard isPresent, isRevealed, !item.flying, !Self.reducesMotion, let screen = panel.screen,
              let card = cardFrame(for: item.id),
              let image = item.thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        CaptureFlight.fall(image: image, card: card, tilt: CGFloat(item.tilt), pinned: item.kept, on: screen)
    }

    /// Where a card will hang, in screen coordinates, using the same layout
    /// as the line view.
    private func cardFrame(for id: UUID) -> CGRect? {
        guard let index = line.items.firstIndex(where: { $0.id == id }) else { return nil }
        let width = panel.frame.width
        let x = Layout.x(index: index, count: line.items.count, width: width,
                         visible: line.visibleCount, scroll: line.scroll, pinned: line.pinnedLead)
        let viewTop = Layout.ropeY(x: x, width: width) - Layout.pinAbove
        let cardTop = viewTop + PeggedView.cardOffsetBelowTop
        let size = PeggedView.cardSize(for: line.items[index].thumb.size)
        return CGRect(x: panel.frame.minX + x - size.width / 2,
                      y: panel.frame.maxY - cardTop - size.height,
                      width: size.width, height: size.height)
    }

    /// Decides whether the panel is ordered in at all: something to show,
    /// and no full screen app on that screen unless you asked for the line.
    private func refresh() {
        // Opened on purpose, with the shortcut or the menu, it comes down on
        // any desktop and over full screen apps too.
        let screen = panel.screen ?? LinePanel.screenUnderPointer()
        let blocked = !openedOnPurpose
            && (screen.map { FullScreen.blocksLine(on: $0) || OneDesktop.blocksLine(on: $0) } ?? false)
        if wanted && !blocked {
            present()
        } else {
            dismiss()
        }
        // The cursor is watched while there is a line, even tucked away,
        // to notice it pushing against the top edge.
        if wanted { startMouseTracking() } else { stopMouseTracking() }
    }

    private func present() {
        guard !isPresent else { return }
        isPresent = true
        panel.alphaValue = 1
        // The window itself only comes in while the line is down; see setRevealed.
        if isRevealed { panel.orderFrontRegardless() }
    }

    private func dismiss() {
        guard isPresent else { return }
        isPresent = false
        setRevealed(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.isPresent else { return }
            self.panel.orderOut(nil)
        }
    }

    /// The line is one window on every Space. After a long time running,
    /// macOS can leave it bound to a single Space, where ordering it in does
    /// nothing on the others while captures keep arriving (#80). Quitting and
    /// opening the app again fixes it because the window is new, so do the
    /// same here: a fresh window with the same contents, in the same place.
    private func keepOnActiveSpace() {
        guard isPresent, isRevealed, panel.isVisible, !panel.isOnActiveSpace else { return }
        log.notice("The line was not on the active Space; making its window again")
        let old = panel!
        let content = old.contentView
        old.contentView = NSView()
        old.orderOut(nil)
        let fresh = LinePanel(content: content ?? NSView())
        fresh.onScroll = old.onScroll
        fresh.setFrame(old.frame, display: false)
        fresh.ignoresMouseEvents = old.ignoresMouseEvents
        fresh.alphaValue = old.alphaValue
        panel = fresh
        fresh.orderFrontRegardless()
    }

    private func reveal(pinned: Bool = false, peekFor seconds: TimeInterval = 0) {
        guard isPresent else { return }
        if pinned { self.pinned = true }
        if seconds > 0 { peekUntil = Date().addingTimeInterval(seconds) }
        awaySince = nil
        setRevealed(true)
    }

    private func setRevealed(_ on: Bool) {
        guard on != isRevealed else { return }
        isRevealed = on
        line.revealed = on
        // It always comes down showing the newest.
        if on { line.scroll = 0 }
        // Tucked away, the line leaves no window behind: an invisible strip
        // over the top of the screen would still sit above other apps for
        // anything that checks what is on top, like screen automation.
        if on {
            if isPresent {
                panel.orderFrontRegardless()
                DispatchQueue.main.async { [weak self] in self?.keepOnActiveSpace() }
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, !self.isRevealed else { return }
                self.panel.orderOut(nil)
            }
        }
        if !on {
            // Tucked away by any means, a search under way ends with it.
            if searchBar?.isShown == true { endSearch(tuckAway: false) }
            zoom.hide()
            undoAnchor = nil
            holdPutBackKey(false)
            line.clearSelection()
            holdSelectionKeys(false)
            pinned = false
            peekUntil = .distantPast
            panel.ignoresMouseEvents = true
            // Opened on purpose lasts until the line tucks away, however that
            // happens: an empty line then goes, as with the shortcut, and over
            // a full screen app the line goes too.
            if keepOpen || openedOnPurpose {
                keepOpen = false
                openedOnPurpose = false
                if line.liveCount == 0 { wanted = false }
                refresh()
            }
        }
    }

    // MARK: Searching the line


    /// Brings the line down and opens the search field under it.
    private func startSearch() {
        if !isRevealed { toggle() }
        keepOpen = true
        pinned = true
        searchBar.show(below: panel.frame)
    }

    /// Return copies the newest photo, note or link that matches, and the
    /// line goes back up, as after picking a result in Spotlight.
    private func copyFirstMatch() {
        guard line.isSearching, let item = line.shown.last(where: { !$0.falling }) else { return }
        line.copy(item.id)
        endSearch(tuckAway: true)
    }

    /// The whole line comes back. With Escape it also tucks away; after a
    /// click elsewhere it stays as it is.
    private func endSearch(tuckAway: Bool) {
        line.query = ""
        searchBar.hide()
        if tuckAway, isRevealed { setRevealed(false) }
    }

    @objc private func toggle() {
        if isRevealed {
            setRevealed(false)
        } else {
            keepOpen = true
            wanted = true
            openedOnPurpose = true
            panel.placeOnScreen()
            updateCapacity()
            refresh()
            reveal(pinned: true)
        }
    }

    private func startMouseTracking() {
        guard mouseTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func stopMouseTracking() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        panel.ignoresMouseEvents = true
        holdPutBackKey(false)
        holdPhotoKeys(over: nil)
        holdSelectionKeys(false)
    }

    /// How long the cursor rests against the top edge before the line comes
    /// down. Short enough to feel instant, long enough that a quick trip to
    /// the menu bar does not trigger it.
    /// The menu bar strip at the top of a screen. With an auto-hiding menu
    /// bar the visible frame reaches the top, so the system thickness is used.
    static func menuBarBand(of screen: NSScreen) -> NSRect {
        var h = screen.frame.maxY - screen.visibleFrame.maxY
        if h < 1 { h = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top) }
        return NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
    }

    /// Whether Mission Control is open. There is no API for it, but while it
    /// is, the system's WindowManager covers each screen with a window on
    /// level 19, which it has at no other time. Owner, level and size need no
    /// permission to read, unlike window titles. Asked only when the line is
    /// about to come down and, twice a second, while it is down.
    static var missionControlIsOpen: Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        // Both its shield over the screen, on level 19, and its row of
        // desktops along the top, on level 14: Stage Manager and the other
        // things WindowManager draws do not show the two together.
        func shows(level: Int, minHeight: CGFloat) -> Bool {
            windows.contains { window in
                guard window[kCGWindowOwnerName as String] as? String == "WindowManager",
                      window[kCGWindowLayer as String] as? Int == level,
                      let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
                return (bounds["Width"] ?? 0) >= 400 && (bounds["Height"] ?? 0) >= minHeight
            }
        }
        return shows(level: 19, minHeight: 300) && shows(level: 14, minHeight: 40)
    }

    /// The camera housing, on screens that have one. Never part of the area.
    static func notch(of screen: NSScreen) -> NSRect? {
        guard var left = screen.auxiliaryTopLeftArea, var right = screen.auxiliaryTopRightArea else { return nil }
        // Given relative to the screen on some systems, in global coordinates
        // on others. The area left of the notch starts at the screen's left edge.
        if abs(left.minX - screen.frame.minX) > 1 {
            left = left.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
            right = right.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
        }
        guard right.minX > left.maxX else { return nil }
        let bar = menuBarBand(of: screen)
        return NSRect(x: left.maxX, y: bar.minY, width: right.minX - left.maxX, height: bar.height)
    }

    /// The parts of a screen's menu bar that bring the line down with `area`,
    /// leaving the notch out as set, or as asked for a preview.
    func revealRects(_ area: RevealArea, on screen: NSScreen, leavingOutNotch: Bool? = nil) -> [NSRect] {
        area.rects(bar: Self.menuBarBand(of: screen),
                   notch: (leavingOutNotch ?? RevealArea.leavesOutNotch) ? Self.notch(of: screen) : nil,
                   icon: statusItem?.button?.window?.frame)
    }


    /// A click anywhere in the top bar of any screen, a menu or an icon, puts the line away.
    private func watchMenuBarClicks() {
        let handler: (NSEvent?) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // A new click ends the previous menu interaction. If this
                // click performs another undoable action it gets a new anchor.
                self.releaseUndoAnchor()
                let p = NSEvent.mouseLocation
                guard NSScreen.screens.contains(where: { NSMouseInRect(p, Self.menuBarBand(of: $0), false) }) else { return }
                self.menuBarSuppressed = true
                self.hotZoneSince = nil
                if self.isRevealed {
                    self.pinned = false
                    self.setRevealed(false)
                }
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handler) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { e in handler(e); return e }) {
            clickMonitors.append(local)
        }
    }
    /// How long the cursor is away before the line tucks back up.
    private static let retractDelay: TimeInterval = 0.5

    private func tick() {
        guard !regionPicker.isSelecting else { return }
        let mouse = NSEvent.mouseLocation
        let now = Date()

        let screenUnderPointer = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
        let inMenuBar = screenUnderPointer.map { NSMouseInRect(mouse, Self.menuBarBand(of: $0), false) } ?? false
        if !inMenuBar { menuBarSuppressed = false }
        let inRevealBand = screenUnderPointer.map { screen in
            revealRects(RevealArea.current, on: screen).contains { NSMouseInRect(mouse, $0, false) }
        } ?? false

        guard isRevealed else {
            holdPutBackKey(false)
            holdPhotoKeys(over: nil)
            holdSelectionKeys(false)
            line.closeGaps()
            // Resting in the middle of the menu bar brings the line down on
            // that screen. Pushing against the top edge is part of it, and it
            // also works when another display sits above and the pointer
            // never stops.
            // An empty line stays up there: only the shortcut and the menu
            // bring it down on purpose.
            if editors.isEmpty, line.liveCount > 0, Self.opensFromMenuBar, let screen = screenUnderPointer,
               inRevealBand, !menuBarSuppressed, !AreaEditor.isOpen {
                // The wait counts only while the pointer rests: moving on
                // starts it again.
                if let anchor = hotZoneAnchor, hypot(mouse.x - anchor.x, mouse.y - anchor.y) > RevealArea.stillness {
                    hotZoneSince = nil
                }
                if hotZoneSince == nil { hotZoneAnchor = mouse }
                let since = hotZoneSince ?? now
                hotZoneSince = since
                guard now.timeIntervalSince(since) >= RevealArea.delay else { return }
                // Asked of the window server only once the wait is over, not
                // thirty times a second: a full screen app, another desktop or
                // Mission Control start the wait again instead.
                if FullScreen.blocksLine(on: screen) || OneDesktop.blocksLine(on: screen) || Self.missionControlIsOpen {
                    hotZoneSince = now
                } else {
                    hotZoneSince = nil
                    hotZoneAnchor = nil
                    if panel.screen != screen {
                        panel.placeOnScreen()
                        updateCapacity()
                    }
                    refresh()
                    reveal()
                }
            } else {
                hotZoneSince = nil
            }
            return
        }

        // Mission Control has the top of the screen to itself: its row of
        // desktops is up there. Opened with the line down, the line goes up.
        if now.timeIntervalSince(missionControlCheckedAt) >= 0.5 {
            missionControlCheckedAt = now
            if Self.missionControlIsOpen {
                pinned = false
                setRevealed(false)
                return
            }
        }

        updateMousePassThrough(mouse)
        updateZoom(mouse)

        // The line's zone runs from its lowest point up to the top of the
        // screen, menu bar included, so moving up never hides it.
        var zone = panel.frame
        if let screen = panel.screen { zone.size.height = screen.frame.maxY - zone.minY }
        let inside = NSMouseInRect(mouse, zone, false)
        // While searching, the keys belong to the search field: Space and
        // Delete type, and ⌘Z undoes typing.
        let searching = searchBar?.isShown == true
        let atUndoAnchor = isAtUndoAnchor(mouse)
        if inside && pinned && !searching { pinned = false }
        holdPutBackKey((inside || atUndoAnchor) && !searching && !GrabView.isShowingMenu && !Share.shared.isOpen)
        holdPhotoKeys(over: inside && !searching ? photo(under: mouse) : nil)
        holdSelectionKeys(inside && !searching && !GrabView.isShowingMenu && !Share.shared.isOpen)
        // Gaps left by discarded photos close once the pointer moves away.
        if !inside { line.closeGaps() }

        // A search keeps the line down until Escape or a click elsewhere.
        let busy = pinned || searching || atUndoAnchor || GrabView.isDragging || GrabView.isShowingMenu || Share.shared.isOpen
            || line.pressedID != nil || now < peekUntil
        if inside || busy {
            awaySince = nil
        } else {
            let since = awaySince ?? now
            awaySince = since
            if now.timeIntervalSince(since) >= Self.retractDelay {
                awaySince = nil
                setRevealed(false)
            }
        }
    }

    /// The card under the pointer opens larger below the line. Not while
    /// dragging, in a card's menu, or while one of our windows is in front,
    /// like Quick Look.
    private func updateZoom(_ mouse: NSPoint) {
        guard Zoom.isEnabled, !GrabView.isDragging, !GrabView.isShowingMenu, NSApp.keyWindow == nil,
              let screen = panel.screen else {
            zoom.hide()
            return
        }
        let local = panel.convertPoint(fromScreen: mouse)
        let flipped = CGPoint(x: local.x, y: panel.frame.height - local.y)
        let hit = line.hitRects.first { $0.value.contains(flipped) }
        let item = hit.flatMap { hit in line.items.first { $0.id == hit.key && !$0.falling && !$0.flying } }
        let card = hit.map {
            CGRect(x: panel.frame.minX + $0.value.minX, y: panel.frame.maxY - $0.value.maxY,
                   width: $0.value.width, height: $0.value.height)
        }
        zoom.update(item, card: card, on: screen)
    }

    /// The panel spans the whole width of the screen, so it only accepts the
    /// mouse while the cursor is over a photo. Everywhere else, clicks go to
    /// whatever is underneath.
    private func updateMousePassThrough(_ mouse: NSPoint) {
        guard !GrabView.isDragging else { return }
        let local = panel.convertPoint(fromScreen: mouse)
        let flipped = CGPoint(x: local.x, y: panel.frame.height - local.y)
        let overPhoto = line.hitRects.values.contains { $0.insetBy(dx: -4, dy: -4).contains(flipped) }
        if panel.ignoresMouseEvents == overPhoto {
            panel.ignoresMouseEvents = !overPhoto
        }
    }

    @discardableResult
    private func openEditor(_ id: UUID, url: URL, from rect: CGRect?, focus: Bool = true, initialTool: MarkTool = .rectangle) -> Bool {
        guard let screen = rect.flatMap({ r in NSScreen.screens.first { $0.frame.contains(CGPoint(x:r.midX,y:r.midY)) } })
                ?? LinePanel.screenUnderPointer(),
              let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return false }
        let fromMarks = url.deletingLastPathComponent().standardizedFileURL.path == markedFolder.standardizedFileURL.path
        let saved = fromMarks ? markStore.load(url) : nil
        let base = saved?.image
        guard let image = base ?? CGImageSourceCreateImageAtIndex(source,0,nil) else { return false }
        let document = base == nil ? nil : saved
        setRevealed(false)
        line.setHeld(id,true)
        let editor = MarkPanel(image:image,screen:screen,source:rect,document:document) { [weak self] in
            guard let self else { return }
            self.editors[id] = nil
            self.line.setHeld(id,false)
            self.line.land(id)
        }
        if document == nil { editor.canvas.tool = initialTool }
        editor.onReturnToLine = { [weak self] data, frame in
            guard let self else { throw CocoaError(.fileWriteUnknown) }
            if let data {
                try self.line.keepMarkedImage(data, for:id, in:self.markedFolder,
                                              store:self.markStore, replacing:document != nil)
            }
            self.editors[id] = nil
            self.hangBack(id, from: frame, explicit: true)
        }
        editors[id] = editor
        // Auto-copy users can paste immediately in the previous app.
        if focus { editor.presentMark() } else { editor.orderFrontRegardless() }
        return true
    }

    // MARK: Holding

    /// Takes a photo off the line to hold in front of you. The line goes
    /// up, so it is out of the way of the photo you are looking at.
    private func hold(_ id: UUID) {
        guard let item = line.items.first(where: { $0.id == id && !$0.falling && !$0.held }) else { return }
        if !isText(item.url), !item.isRecording {
            if !openEditor(id,url:item.url,from:nil) { NSSound.beep() }
            return
        }
        line.setHeld(id, true)
        Held.show(id, url: item.url, line: line) { [weak self] id, frame in self?.hangBack(id, from: frame) }
    }

    /// Back onto its clip: the line comes down and the photo flies home.
    private func hangBack(_ id: UUID, from frame: CGRect, explicit: Bool = false) {
        line.setHeld(id, false)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? LinePanel.screenUnderPointer()
        if explicit {
            // An intentional unpin also works when automatic peeks are off.
            openedOnPurpose = true
            panel.placeOnScreen(screen)
            updateCapacity()
            wanted = true
            refresh()
            reveal(peekFor: 1.25)
        } else {
            comeDown(on: screen)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.fly(id, from: frame)
        }
    }

    // MARK: Hang on Tendedero

    /// The service macOS lists for images and text files in Finder and
    /// elsewhere. What you hang yourself is pinned, and the line comes down
    /// to show it. A text file is copied in as a note.
    @objc func hangOnLine(_ pasteboard: NSPasteboard, userData: String?,
                          error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return }
        comeDown(on: nil)
        var any = false
        for url in urls {
            let hung = NoteFolder.isTextFile(url) ? NoteFolder.adopt(url) : url
            if let hung, line.hangKept(hung) { any = true }
        }
        if !any { NSSound.beep() }
    }

    // MARK: Keys over a photo

    /// Delete and Space while the pointer rests on a photo: Delete does what
    /// its corner button does, Space takes a quick look, as in Finder. Like
    /// ⌘Z, they are borrowed as hot keys only then, so every other app keeps
    /// them.
    private var photoKeys: [HotKey] = []
    private var photoKeysFor: UUID?

    private func holdPhotoKeys(over id: UUID?) {
        let id = id.flatMap { id in line.items.first { $0.id == id && !$0.falling && !$0.held }?.id }
        guard id != photoKeysFor else { return }
        photoKeysFor = id
        photoKeys = []
        guard let id else { return }
        photoKeys = [
            HotKey(Shortcut(keyCode: kVK_Delete, modifiers: [], key: "\u{8}")) { [weak self] in
                guard let line = self?.line else { return }
                let ids = line.selectedItems.map(\.id)
                if ids.isEmpty { line.pressCorner(id) } else { line.discard(ids) }
            },
            HotKey(Shortcut(keyCode: kVK_Space, modifiers: [], key: " ")) { [weak self] in
                self?.quickLookToggle(id)
            },
        ].compactMap { $0 }
    }

    /// Like Delete and undo, these belong to the line only while the
    /// pointer is over it. Selection never takes focus from another app.
    private var selectionKeys: [HotKey] = []
    private var selectionKeysHeld = false

    private func holdSelectionKeys(_ hold: Bool) {
        let hold = hold && !line.selectedIDs.isEmpty
        guard hold != selectionKeysHeld else { return }
        selectionKeysHeld = hold
        selectionKeys = []
        guard hold else { return }
        selectionKeys = [
            HotKey(Shortcut(keyCode: kVK_Escape, modifiers: [], key: "\u{1b}")) { [weak self] in
                self?.line.clearSelection()
            },
            HotKey(Shortcut(keyCode: kVK_ANSI_C, modifiers: [.command], key: "c")) { [weak self] in
                guard let line = self?.line else { return }
                line.copy(line.selectedItems.map(\.id))
            },
        ].compactMap { $0 }
    }

    /// The photo whose card is under the pointer, if any.
    private func photo(under mouse: NSPoint) -> UUID? {
        let local = panel.convertPoint(fromScreen: mouse)
        let flipped = CGPoint(x: local.x, y: panel.frame.height - local.y)
        return line.hitRects.first { $0.value.contains(flipped) }?.key
    }

    /// Space opens Quick Look, and closes it again if it is already open.
    private func quickLookToggle(_ id: UUID) {
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.orderOut(nil)
        } else {
            line.quickLook(id)
        }
    }

    // MARK: Putting back

    /// ⌘Z while the pointer is on the line or where its menu just closed.
    /// The line never takes the keyboard, so it only borrows ⌘Z then as a
    /// hot key. Everywhere else
    /// ⌘Z stays the undo of the app you are in.
    private var putBackKey: HotKey?
    private var putBackMonitor: Any?
    private var undoAnchor: (point: NSPoint, application: pid_t?)?

    /// Key events delivered to Tendedero itself also need a route to undo,
    /// such as after a menu activates it. The global hot key covers other
    /// apps; this consumes only a local key in the same narrow undo scope.
    private func watchPutBackKey() {
        putBackMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.putBackKey != nil,
                  !GrabView.isShowingMenu, !Share.shared.isOpen,
                  Int(event.keyCode) == Shortcut.putBack.keyCode,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command else { return event }
            self.putBack()
            return nil
        }
    }

    private func keepUndoAtPointer() {
        guard isRevealed else { return }
        undoAnchor = (NSEvent.mouseLocation, NSWorkspace.shared.frontmostApplication?.processIdentifier)
        holdPutBackKey(true)
    }

    /// A context menu can end below the photo band. Keep that spot part of
    /// the undo interaction until the pointer moves, another app is chosen,
    /// or a new click starts something else. Other apps keep their own undo.
    private func isAtUndoAnchor(_ point: NSPoint) -> Bool {
        guard let anchor = undoAnchor else { return false }
        guard line.canPutBack,
              abs(point.x - anchor.point.x) <= 12, abs(point.y - anchor.point.y) <= 12,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == anchor.application else {
            releaseUndoAnchor()
            return false
        }
        return true
    }

    private func releaseUndoAnchor() {
        guard undoAnchor != nil else { return }
        undoAnchor = nil
        holdPutBackKey(false)
        itemsChanged()
    }

    /// Set when another app holds ⌘Z, so it is not asked for again on every
    /// tick, only the next time the pointer comes to the line.
    private var putBackKeyRefused = false

    private func holdPutBackKey(_ hold: Bool) {
        guard hold && line.canPutBack else {
            putBackKey = nil
            putBackKeyRefused = false
            return
        }
        guard putBackKey == nil, !putBackKeyRefused else { return }
        putBackKey = HotKey(Shortcut.putBack) { [weak self] in self?.putBack() }
        putBackKeyRefused = putBackKey == nil
    }

    /// From the menu the line is usually up, so it comes down for a moment
    /// to show the photos going back.
    private func putBack() {
        if !isRevealed {
            panel.placeOnScreen()
            updateCapacity()
            wanted = true
            refresh()
            reveal(peekFor: 2.5)
        }
        line.putBack()
    }

    // MARK: Shortcut

    private func registerShortcut() {
        hotKey = nil
        guard let shortcut = Shortcut.current else { return }
        hotKey = HotKey(shortcut) { [weak self] in self?.toggle() }
    }

    private func registerSearchShortcut() {
        searchHotKey = nil
        guard let shortcut = Shortcut.search else { return }
        searchHotKey = HotKey(shortcut) { [weak self] in self?.startSearch() }
    }

    private func changeShortcut() {
        record(\.current, register: registerShortcut, other: registerSearchShortcut,
               registered: { [weak self] in self?.hotKey != nil })
    }

    private func changeSearchShortcut() {
        record(\.search, register: registerSearchShortcut, other: registerShortcut,
               registered: { [weak self] in self?.searchHotKey != nil })
    }

    /// Both shortcuts are off while recording, so pressing either one
    /// records it instead of showing or searching the line.
    private func record(_ setting: ReferenceWritableKeyPath<Shortcut.Type, Shortcut?>,
                        register: @escaping () -> Void, other: @escaping () -> Void,
                        registered: @escaping () -> Bool) {
        hotKey = nil
        searchHotKey = nil
        ShortcutRecorder.shared.record { result in
            // The other one first, so taking its keys fails below.
            other()
            if let result {
                let previous = Shortcut.self[keyPath: setting]
                Shortcut.self[keyPath: setting] = result
                register()
                // Taken by another app, or by the other shortcut: keep the
                // one that worked.
                if result != nil && !registered() {
                    NSSound.beep()
                    Shortcut.self[keyPath: setting] = previous
                }
            }
            register()
        }
    }

    /// Keep on line's own number, from 1 to 100: a field with arrows, as in
    /// any dialog that asks for a number. Starts from the number in use.
    private func askKeep() {
        let alert = NSAlert()
        alert.messageText = L("Keep on line")
        alert.informativeText = L("How many photos the line keeps, from 1 to 100.")
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Cancel"))
        if let icon = NSImage(named: "PinMark") ?? NSApp.applicationIconImage { alert.icon = icon }

        let range = Line.keepRange
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: range.lowerBound)
        formatter.maximum = NSNumber(value: range.upperBound)
        let field = NSTextField(frame: NSRect(x: 0, y: 2, width: 60, height: 22))
        field.formatter = formatter
        field.alignment = .right
        field.integerValue = Line.keepOnLine ?? 25
        let stepper = NSStepper(frame: NSRect(x: 64, y: 0, width: 19, height: 26))
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.integerValue = field.integerValue
        stepper.valueWraps = false
        // The arrows and the field follow each other.
        let link = StepperLink(field: field, stepper: stepper)
        stepper.target = link
        stepper.action = #selector(StepperLink.stepped)
        field.delegate = link
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 84, height: 26))
        box.addSubview(field)
        box.addSubview(stepper)
        alert.accessoryView = box
        alert.window.initialFirstResponder = field

        // In front, so the field takes the keys.
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        withExtendedLifetime(link) {}
        // An empty field, or one the formatter refused, changes nothing.
        guard answer == .alertFirstButtonReturn, let number = field.objectValue as? NSNumber else { return }
        setKeep(min(max(number.intValue, range.lowerBound), range.upperBound))
    }

    private func setKeep(_ n: Int?) {
        guard n != Line.keepOnLine else { return }
        Line.keepOnLine = n
        updateCapacity()
        line.trim()
    }

    private func setSize(_ size: Layout.Size) {
        guard size != Layout.size else { return }
        Layout.size = size
        panel.placeOnScreen(panel.screen)
        updateCapacity()
        line.reloadThumbnails()
    }

    private func updateCapacity() {
        let usable = panel.frame.width - 200
        let fits = max(3, min(12, Int(usable / Layout.spacing)))
        line.visibleCount = fits
        // Fewer than fit is a choice too: five means five.
        line.maxItems = Line.keepOnLine ?? fits
    }

    // MARK: Where the line comes down from

    private static func title(of area: RevealArea) -> String {
        switch area {
        case .middle: return L("Middle of the menu bar")
        case .smallMiddle: return L("Small middle")
        case .whole: return L("Whole menu bar")
        case .topLeft: return L("Top left corner")
        case .topRight: return L("Top right corner")
        case .icon: return L("Tendedero icon only")
        case .custom: return L("Custom…")
        }
    }

    /// Custom…, an area drawn over the menu bar of the screen in use. Once it is kept, the
    /// drawn area is the one in use.
    private func drawArea() {
        guard let screen = LinePanel.screenUnderPointer() else { return }
        let bar = Self.menuBarBand(of: screen)
        // From the drawn area if there is one, else from the area in use.
        let start = (RevealArea.drawn ?? RevealArea.current).spans(bar: bar)
        // Once the menu has closed, so the editor takes the keys.
        DispatchQueue.main.async {
            let bars = NSScreen.screens.map { AreaEditor.Bar(screen: $0, bar: Self.menuBarBand(of: $0), notch: Self.notch(of: $0)) }
            AreaEditor.leavesOutNotch = RevealArea.leavesOutNotch
            AreaEditor.open(bars: bars, on: screen, spans: start) { spans in
                RevealArea.current = .custom(spans)
                AppDelegate.opensFromMenuBar = true
                RevealPreview.shared.show(RevealArea.current)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { RevealPreview.shared.hide() }
            }
        }
    }

    // MARK: Recording

    // Ask before presenting an overlay. macOS owns the consent UI. Returning
    // here avoids a second modal and never auto-starts a capture after consent.
    private func ensureRecordingAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            requestedScreenAccess = false
            return true
        }
        if !requestedScreenAccess {
            requestedScreenAccess = true
            _ = CGRequestScreenCaptureAccess()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    @available(macOS 15.0, *)
    private func toggleRegionRecording() {
        guard recorder.phase == .idle else { recorder.stop(); return }
        guard !regionPicker.isSelecting else { regionPicker.close(); return }
        guard ensureRecordingAccess() else { return }
        pinned = false
        setRevealed(false)
        zoom.hide()
        regionPicker.show { [weak self] region in self?.recorder.toggle(region: region) }
    }

    private func setUpRecording() {
        guard #available(macOS 15.0, *) else { return }
        recorder.onChange = { [weak self] in
            guard let self else { return }
            if self.recorder.phase == .idle || self.recorder.phase == .finishing {
                self.regionPicker.close()
            }
            self.updateStatusIcon()
            if self.waitingForMovie, self.recorder.phase == .idle {
                self.waitingForMovie = false
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        recorder.onSaved = { [weak self] url in self?.hangMovie(url) }
        recorder.onFailure = { [weak self] detail in
            self?.regionPicker.close()
            self?.recordingError(detail)
        }
        recordingShortcut.setEnabled(recordingTapEnabled)
    }

    private func recordingError(_ detail: String) {
        let alert = NSAlert()
        alert.messageText = pm("录屏未完成", "Recording did not finish")
        alert.informativeText = detail
        alert.addButton(withTitle: pm("知道了", "OK"))
        if !CGPreflightScreenCaptureAccess() {
            alert.addButton(withTitle: pm("打开系统设置", "Open System Settings"))
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // Recording files live in a subfolder. Publish only finalized videos,
    // even when the user chose a quiet screenshot mode or disabled Inbox.
    func hangMovie(_ url: URL) {
        guard !line.items.contains(where: { $0.url == url && !$0.falling }) else { return }
        guard line.hang(url, quietly: true) != nil else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        openedOnPurpose = true
        panel.placeOnScreen(LinePanel.screenUnderPointer())
        updateCapacity()
        wanted = true
        refresh()
        reveal(peekFor: 3)
    }

    private func recordingMenuItem() -> NSMenuItem {
        let text: String
        switch recorder.phase {
        case .idle: text = pm("框选区域录屏", "Record selected area")
        case .starting: text = pm("正在开始录屏…", "Starting recording…")
        case .recording: text = pm("停止录屏并挂到晾衣绳", "Stop and hang recording")
        case .finishing: text = recorder.discarding ? pm("正在取消录屏…", "Discarding recording…") : pm("正在保存录屏…", "Saving recording…")
        }
        let title = text + (recordingTapEnabled && recorder.phase != .finishing ? "     ⇧⌘" : "")
        let item = ClosureMenuItem(title) { [weak self] in
            DispatchQueue.main.async {
                if #available(macOS 15.0, *) { self?.toggleRegionRecording() }
            }
        }
        item.image = NSImage(systemSymbolName: recorder.phase == .idle ? "record.circle" : "stop.circle.fill", accessibilityDescription: nil)
        item.toolTip = pm("拖动框选，松开开始。⇧⌘ 完成，单按 Shift 取消。", "Drag to record an area. ⇧⌘ finishes, Shift discards.")
        item.isEnabled = recorder.phase == .idle || recorder.phase == .recording
        return item
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon()
        let menu = NSMenu()
        // Items say themselves whether they can be used, like Take everything
        // down on an empty line.
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
    }

    /// The shirt fills in while copied images are hung, so it shows at a
    /// glance that the clipboard is being watched. It is dimmed while the
    /// line is empty, so resting in the menu bar and seeing nothing come down
    /// does not look broken.
    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        if recorder.phase != .idle {
            let active = recorder.phase == .recording
            statusItem.length = NSStatusItem.variableLength
            button.appearsDisabled = false
            button.image = NSImage(systemSymbolName: active ? "record.circle.fill" : "hourglass", accessibilityDescription: nil)
            button.contentTintColor = .systemRed
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = active ? " " + recorder.elapsed : " …"
            button.toolTip = active ? pm("正在录屏，点击菜单可停止", "Recording. Open menu to stop.") : pm("正在处理录屏", "Processing recording")
            return
        }
        statusItem.length = NSStatusItem.squareLength
        button.title = ""
        button.imagePosition = .imageOnly
        button.contentTintColor = nil
        let on = ClipboardWatcher.isEnabled
        let count = line.liveCount
        let description = on ? L("Tendedero, hanging copied images") : "PinMark"
        let state = count == 0 ? L("The line is empty") : String(format: L("%d on the line"), count)
        let image = NSImage(systemSymbolName: on ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle",
                            accessibilityDescription: "\(description), \(state)")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.appearsDisabled = count == 0
        statusItem.button?.toolTip = "\(description)\n\(state)"
    }

    func menuNeedsUpdate(_ main: NSMenu) {
        main.removeAllItems()
        UserDefaults.standard.synchronize()
        let mode = CaptureMode.current()
        let quick = ClosureMenuItem(pm("截图用途 · ","After capture · ") + mode.title + "…") { [weak self] in
            DispatchQueue.main.async { self?.showModes() }
        }
        quick.image = NSImage(systemSymbolName:mode.symbol,accessibilityDescription:nil)
        if #available(macOS 15.0, *) {
            if recorder.phase != .idle {
                main.addItem(recordingMenuItem())
                if recorder.phase != .finishing {
                    let cancel = ClosureMenuItem(pm("取消并丢弃本次录屏", "Discard this recording") + (recordingTapEnabled ? "     ⇧" : "")) { [weak self] in
                        self?.recorder.cancel()
                    }
                    cancel.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
                    main.addItem(cancel)
                }
            }
            main.addItem(quick)
            if recorder.phase == .idle {
                main.addItem(recordingMenuItem())
                let full = ClosureMenuItem(pm("录制整个屏幕", "Record entire display")) { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.recorder.phase == .idle, !self.regionPicker.isSelecting,
                              self.ensureRecordingAccess() else { return }
                        self.recorder.toggle()
                    }
                }
                full.image = NSImage(systemSymbolName: "display", accessibilityDescription: nil)
                main.addItem(full)
            }
        } else { main.addItem(quick) }
        let menu = NSMenu()
        menu.autoenablesItems = false

        let toggleItem = ClosureMenuItem(isRevealed ? L("Hide line") : L("Show line")) { [weak self] in
            self?.toggle()
        }
        if let shortcut = Shortcut.current, shortcut.key.count == 1 {
            toggleItem.keyEquivalent = shortcut.key
            toggleItem.keyEquivalentModifierMask = shortcut.modifiers
        }
        main.addItem(toggleItem)

        let searchItem = ClosureMenuItem(L("Search the line")) { [weak self] in self?.startSearch() }
        if let shortcut = Shortcut.search, shortcut.key.count == 1 {
            searchItem.keyEquivalent = shortcut.key
            searchItem.keyEquivalentModifierMask = shortcut.modifiers
        }
        searchItem.isEnabled = line.liveCount > 0
        (mode == .find ? main : menu).addItem(searchItem)

        let clearItem = ClosureMenuItem(L("Take everything down")) { [weak self] in
            self?.line.clear()
        }
        clearItem.isEnabled = line.liveCount > 0
        menu.addItem(clearItem)

        let putBackItem = ClosureMenuItem(L("Put back"), key: "z") { [weak self] in
            self?.putBack()
        }
        putBackItem.isEnabled = line.canPutBack
        menu.addItem(putBackItem)

        if !Held.heldIDs.isEmpty {
            menu.addItem(ClosureMenuItem(L("Hang everything back")) { Held.hangEverythingBack() })
        }

        // Where screenshots and other images come from, together.
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L("Screenshots")))
        let handling = Inbox.isEnabled && !inboxUnavailable
        let inbox = ClosureMenuItem(L("Handle screenshots")) { [weak self] in
            self?.setInbox(!handling)
        }
        inbox.state = handling ? .on : .off
        inbox.toolTip = pm("立即保存截图和录屏，关闭系统浮动缩略图，退出后恢复。","Save instantly and hide system thumbnails until quit.")
        menu.addItem(inbox)

        // Where screenshots are saved. Pictures/Tendedero, the hidden folder
        // only for whoever already had it, or a folder of your own.
        let locationItem = NSMenuItem(title: L("Screenshot location"), action: nil, keyEquivalent: "")
        let locations = NSMenu()
        let fm = FileManager.default
        let pictures = fm.displayName(atPath: Inbox.defaultFolder.deletingLastPathComponent().path)
        let ownItem = ClosureMenuItem("\(pictures) › PinMark") { [weak self] in
            self?.setScreenshotFolder(nil)
        }
        ownItem.state = Inbox.folder.standardizedFileURL == Inbox.defaultFolder.standardizedFileURL ? .on : .off
        ownItem.toolTip = Inbox.defaultFolder.path
        locations.addItem(ownItem)
        if Inbox.folder.standardizedFileURL == Inbox.privateFolder.standardizedFileURL {
            let hidden = NSMenuItem(title: L("Tendedero’s hidden folder"), action: nil, keyEquivalent: "")
            hidden.state = .on
            hidden.toolTip = Inbox.privateFolder.path
            locations.addItem(hidden)
        }
        if let custom = Inbox.customFolder {
            let selected = NSMenuItem(title: fm.displayName(atPath: custom.path), action: nil, keyEquivalent: "")
            selected.state = .on
            selected.toolTip = custom.path
            locations.addItem(selected)
        }
        locations.addItem(.separator())
        locations.addItem(ClosureMenuItem(L("Choose Folder…")) { [weak self] in self?.chooseScreenshotFolder() })
        locationItem.submenu = locations
        menu.addItem(locationItem)

        menu.addItem(ClosureMenuItem(L("Open screenshots folder")) { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.open(self.watcher?.folder ?? ScreenshotWatcher.screenshotFolder())
        })

        let folderItem = NSMenuItem(title: L("Also watch folders"), action: nil, keyEquivalent: "")
        let folderMenu = NSMenu()
        folderMenu.autoenablesItems = false
        let folders = Self.extraFolders
        // Each folder is ticked: a click stops watching it, as with any
        // ticked item. Holding Option turns it into Show in Finder.
        for folder in folders {
            let name = FileManager.default.displayName(atPath: folder.path)
            let item = ClosureMenuItem(name) { [weak self] in
                AppDelegate.extraFolders.removeAll { $0.standardizedFileURL == folder.standardizedFileURL }
                self?.startWatcher()
            }
            item.state = .on
            folderMenu.addItem(item)
            let reveal = ClosureMenuItem(String(format: L("Show “%@” in Finder"), name)) {
                NSWorkspace.shared.open(folder)
            }
            reveal.isAlternate = true
            reveal.keyEquivalentModifierMask = .option
            folderMenu.addItem(reveal)
        }
        if !folders.isEmpty { folderMenu.addItem(.separator()) }
        let add = ClosureMenuItem(L("Add Folder…")) { [weak self] in self?.chooseExtraFolder() }
        add.isEnabled = folders.count < Self.maxExtraFolders
        folderMenu.addItem(add)
        folderItem.submenu = folderMenu
        menu.addItem(folderItem)

        let copyItem = ClosureMenuItem(L("Copy each screenshot")) {
            AppDelegate.copiesScreenshots.toggle()
        }
        copyItem.state = Self.copiesScreenshots ? .on : .off
        copyItem.toolTip = pm("开启后，截图时会替换剪贴板内容。","Replace clipboard contents with each capture.")
        if mode != .copy && mode != .find { menu.addItem(copyItem) }

        // What you copy, in a section of its own: each kind is its own choice.
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L("Hang what you copy")))
        let kinds: [(String, String, ReferenceWritableKeyPath<ClipboardWatcher.Type, Bool>)] = [
            (L("Images"), L("Images you copy hang on the line too"), \.imagesEnabled),
            (L("Text"), L("Text you copy hangs on the line too"), \.textEnabled),
            (L("Links"), L("Links you copy hang on the line too"), \.linksEnabled),
        ]
        for (title, tip, key) in kinds {
            let item = ClosureMenuItem(title) { [weak self] in
                ClipboardWatcher.self[keyPath: key].toggle()
                self?.refreshClipboardWatcher()
            }
            item.state = ClipboardWatcher.self[keyPath: key] ? .on : .off
            item.toolTip = tip
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let bringDown = NSMenuItem(title: L("Bring the line down"), action: nil, keyEquivalent: "")
        let options = NSMenu()
        // When it comes down: something new, then the pointer.
        let peek = ClosureMenuItem(L("When something new hangs")) {
            AppDelegate.peeksAtNew.toggle()
        }
        peek.state = Self.peeksAtNew ? .on : .off
        if mode.floats { options.addItem(peek) }

        // Resting the pointer: where in the menu bar, lit up on the bar itself
        // while the menu is open, and how long. Nowhere turns it off.
        let rests = NSMenuItem(title: L("When the pointer rests in the menu bar"), action: nil, keyEquivalent: "")
        rests.state = Self.opensFromMenuBar ? .on : .off
        let pointer = NSMenu()
        pointer.autoenablesItems = false
        pointer.delegate = AreaMenuPreview.shared
        let current = RevealArea.current
        let on = Self.opensFromMenuBar
        pointer.addItem(.sectionHeader(title: L("Area")))
        for area in RevealArea.fixed {
            let item = ClosureMenuItem(Self.title(of: area)) {
                RevealArea.current = area
                AppDelegate.opensFromMenuBar = true
            }
            item.state = on && area == current ? .on : .off
            item.representedObject = AreaMenuPreview.Box(area)
            pointer.addItem(item)
        }
        let nowhere = ClosureMenuItem(L("Nowhere (shortcut only)")) { AppDelegate.opensFromMenuBar = false }
        nowhere.state = on ? .off : .on
        nowhere.representedObject = AreaMenuPreview.nowhere
        pointer.addItem(nowhere)
        // An area of your own, drawn over the menu bar, as Keep on line asks
        // for its own number: ticked while in use, and opened again to change it.
        let drawn = RevealArea.drawn
        let customItem = ClosureMenuItem(L("Custom…")) { [weak self] in self?.drawArea() }
        customItem.state = { if on, case .custom = current { return .on } else { return .off } }()
        if let drawn { customItem.representedObject = AreaMenuPreview.Box(drawn) }
        pointer.addItem(customItem)
        // For any area, and only where there is a notch.
        if NSScreen.screens.contains(where: { Self.notch(of: $0) != nil }) {
            pointer.addItem(.separator())
            let notchItem = ClosureMenuItem(L("Leave out the notch")) { RevealArea.leavesOutNotch.toggle() }
            notchItem.state = RevealArea.leavesOutNotch ? .on : .off
            notchItem.isEnabled = on
            // Hovered, it shows the area in use without the notch.
            notchItem.representedObject = AreaMenuPreview.Box(current, leavingOutNotch: true)
            pointer.addItem(notchItem)
        }
        pointer.addItem(.separator())
        pointer.addItem(.sectionHeader(title: L("Delay")))
        for (delay, title) in zip(RevealArea.delays, [L("Short wait"), L("Medium wait"), L("Long wait"), L("Very long wait")]) {
            let item = ClosureMenuItem(title) { RevealArea.delay = delay }
            item.state = delay == RevealArea.delay ? .on : .off
            item.isEnabled = on
            pointer.addItem(item)
        }
        rests.submenu = pointer
        options.addItem(rests)

        // Where it may come down, after when.
        options.addItem(.separator())
        let fullScreen = ClosureMenuItem(L("Over full screen apps")) { [weak self] in
            FullScreen.showLineOver.toggle()
            self?.refresh()
        }
        fullScreen.state = FullScreen.showLineOver ? .on : .off
        options.addItem(fullScreen)
        // Set on the desktop you are on; the shortcut still works everywhere.
        let oneDesktop = ClosureMenuItem(L("Only on this desktop")) { [weak self] in
            if OneDesktop.chosen != nil {
                OneDesktop.chosen = nil
            } else if let screen = LinePanel.screenUnderPointer() {
                OneDesktop.chosen = OneDesktop.current(on: screen)
            }
            self?.refresh()
        }
        oneDesktop.state = OneDesktop.chosen != nil ? .on : .off
        options.addItem(oneDesktop)
        bringDown.submenu = options
        menu.addItem(bringDown)

        let keepItem = NSMenuItem(title: L("Keep on line"), action: nil, keyEquivalent: "")
        let keeps = NSMenu()
        let fit = ClosureMenuItem(L("As many as fit")) { [weak self] in self?.setKeep(nil) }
        fit.state = Line.keepOnLine == nil ? .on : .off
        keeps.addItem(fit)
        // Any number from 1 to 100, typed in a small dialog.
        // Once the menu has closed, so the dialog opens on its own.
        let custom = ClosureMenuItem(L("Custom…")) { [weak self] in DispatchQueue.main.async { self?.askKeep() } }
        custom.state = Line.keepOnLine != nil ? .on : .off
        // The number in use, greyed out at the right of the item, where a
        // menu shows an item's keys.
        if let n = Line.keepOnLine {
            let style = NSMutableParagraphStyle()
            style.tabStops = [NSTextTab(textAlignment: .right, location: 190)]
            let font = NSFont.menuFont(ofSize: 0)
            let title = NSMutableAttributedString(string: L("Custom…") + "\t",
                                                  attributes: [.font: font, .paragraphStyle: style])
            title.append(NSAttributedString(string: String(format: L("%d photos"), n),
                                            attributes: [.font: font, .paragraphStyle: style,
                                                         .foregroundColor: NSColor.secondaryLabelColor]))
            custom.attributedTitle = title
        }
        keeps.addItem(custom)
        // What happens to the oldest photo once the line is full.
        keeps.addItem(.separator())
        keeps.addItem(.sectionHeader(title: L("When the line is full")))
        for (trashes, title) in [(false, L("Leave the oldest in its folder")), (true, L("Move the oldest to the Trash"))] {
            let item = ClosureMenuItem(title) { Line.trashesOverflow = trashes }
            item.state = Line.trashesOverflow == trashes ? .on : .off
            keeps.addItem(item)
        }
        keepItem.submenu = keeps
        menu.addItem(keepItem)

        let sizeItem = NSMenuItem(title: L("Size"), action: nil, keyEquivalent: "")
        let sizes = NSMenu()
        for (size, title) in [(Layout.Size.small, L("Small")), (.medium, L("Medium")), (.large, L("Large"))] {
            let item = ClosureMenuItem(title) { [weak self] in self?.setSize(size) }
            item.state = Layout.size == size ? .on : .off
            sizes.addItem(item)
        }
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        let zoomItem = ClosureMenuItem(L("Zoom on hover")) { [weak self] in
            Zoom.isEnabled.toggle()
            if !Zoom.isEnabled { self?.zoom.hide() }
        }
        zoomItem.state = Zoom.isEnabled ? .on : .off
        menu.addItem(zoomItem)

        let shortcutItem = NSMenuItem(title: L("Shortcut"), action: nil, keyEquivalent: "")
        let shortcuts = NSMenu()
        // One for showing the line, one for searching it, each with its
        // own Change Shortcut….
        let shortcutKinds: [(String, Shortcut?, () -> Void)] = [
            (L("Show line"), Shortcut.current, { [weak self] in self?.changeShortcut() }),
            (L("Search the line"), Shortcut.search, { [weak self] in self?.changeSearchShortcut() }),
        ]
        for (i, kind) in shortcutKinds.enumerated() {
            if i > 0 { shortcuts.addItem(.separator()) }
            shortcuts.addItem(.sectionHeader(title: kind.0))
            let current = NSMenuItem(title: kind.1?.display ?? L("None"), action: nil, keyEquivalent: "")
            current.isEnabled = false
            shortcuts.addItem(current)
            shortcuts.addItem(ClosureMenuItem(L("Change Shortcut…"), handler: kind.2))
        }
        if #available(macOS 15.0, *) {
            shortcuts.addItem(.separator())
            let tap = ClosureMenuItem(pm("轻按 ⇧⌘ 开始或停止录屏", "Tap ⇧⌘ to start or stop recording")) { [weak self] in
                guard let self else { return }
                UserDefaults.standard.set(self.recordingTapEnabled, forKey: "disableRecordingTap")
                self.recordingShortcut.setEnabled(self.recordingTapEnabled)
            }
            tap.state = recordingTapEnabled ? .on : .off
            shortcuts.addItem(tap)
        }
        shortcutItem.submenu = shortcuts
        menu.addItem(shortcutItem)

        menu.addItem(.separator())

        let sound = ClosureMenuItem(L("Sounds")) { [weak self] in
            guard let self else { return }
            self.line.soundOn.toggle()
        }
        sound.state = line.soundOn ? .on : .off
        menu.addItem(sound)

        let login = ClosureMenuItem(L("Open at login")) {
            AppDelegate.toggleLaunchAtLogin()
        }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        main.addItem(.separator())
        let more = NSMenuItem(title:pm("更多晾衣绳选项","More line options"),action:nil,keyEquivalent:"")
        more.submenu = menu
        main.addItem(more)
        main.addItem(ClosureMenuItem(pm("关于原作与 Codex 调整…","Credits and Codex setup…")) { [weak self] in
            DispatchQueue.main.async { self?.showCredits() }
        })
        main.addItem(ClosureMenuItem(pm("退出 PinMark","Quit PinMark"), key:"q") { NSApp.terminate(nil) })
    }

    private static func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L("Could not change the login setting")
            alert.informativeText = L("Move Tendedero to the Applications folder and try again.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: Quick Look

    /// With no window of ours in front, Quick Look finds its controller here.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLook.shared.take(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLook.shared.release(panel)
    }

}

/// Keeps a number field and its arrows showing the same number.
final class StepperLink: NSObject, NSTextFieldDelegate {
    private let field: NSTextField
    private let stepper: NSStepper

    init(field: NSTextField, stepper: NSStepper) {
        self.field = field
        self.stepper = stepper
    }

    @objc func stepped() { field.integerValue = stepper.integerValue }

    func controlTextDidChange(_ notification: Notification) {
        stepper.integerValue = field.integerValue
    }
}
