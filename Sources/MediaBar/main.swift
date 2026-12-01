import AppKit

struct Track: Decodable {
    struct Command: Decodable { let id: Int; let enabled: Bool }
    let artworkData: String?
    let duration: Double?
    let elapsedTime: Double?
    let timestamp: String?
    let playbackRate: Double?
    let contentItemIdentifier: String?
    let title: String?
    let artist: String?
    let playing: Bool?
    let supportedCommands: [Command]?
    func supports(_ id: Int) -> Bool {
        supportedCommands?.contains { $0.id == id && $0.enabled } ?? false
    }
    var label: String {
        [artist, title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " – ")
    }
}

final class MediaController {
    private let queue = DispatchQueue(label: "MediaBar.media")
    private let executable = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"].first {
        FileManager.default.isExecutableFile(atPath: $0)
    }
    var available: Bool { executable != nil }
    private func run(_ args: [String]) -> Data? {
        guard let executable else { return nil }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch { return nil }
    }
    func refresh(_ completion: @escaping (Track?) -> Void) {
        queue.async {
            let track = self.run(["get"]).flatMap {
                try? JSONDecoder().decode(Track.self, from: $0)
            }
            DispatchQueue.main.async { completion(track) }
        }
    }
    func seek(_ seconds: Double, completion: @escaping (Track?) -> Void) {
        queue.async {
            _ = self.run(["seek", String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), seconds)])
            self.refresh(completion)
        }
    }
    func command(_ id: Int, completion: @escaping (Track?) -> Void) {
        queue.async {
            _ = self.run(["send", String(id)])
            self.refresh(completion)
        }
    }
}

final class MarqueeButton: NSButton {
    private var tracking: NSTrackingArea?
    private var scrollTimer: Timer?
    private var hovered = false
    private var offset: CGFloat = 0
    private var startTime: TimeInterval = 0
    private var fullText: NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.menuBarFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor
        ])
    }
    override var title: String {
        didSet {
            if oldValue != title { resetScroll(); if hovered { beginScroll() } }
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) {
        guard !hovered else { return }
        hovered = true
        beginScroll()
    }
    override func mouseExited(with event: NSEvent) {
        hovered = false
        resetScroll()
    }
    private func resetScroll() {
        scrollTimer?.invalidate()
        scrollTimer = nil
        offset = 0
        needsDisplay = true
    }
    private func beginScroll() {
        resetScroll()
        guard fullText.size().width > bounds.width - 6,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        startTime = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let distance = max(0, self.fullText.size().width - self.bounds.width + 6)
            guard distance > 0 else { return }
            let travel = max(0.35, Double(distance / 35))
            let phase = (ProcessInfo.processInfo.systemUptime - self.startTime)
                .truncatingRemainder(dividingBy: 2 * travel + 1.6)
            // Ease into motion and glide back instead of jumping to the start.
            let fraction: Double
            if phase < 0.6 { fraction = 0 }
            else if phase < 0.6 + travel { fraction = (phase - 0.6) / travel }
            else if phase < 1.6 + travel { fraction = 1 }
            else { fraction = 1 - (phase - 1.6 - travel) / travel }
            let t = min(1, max(0, fraction))
            self.offset = distance * CGFloat(t * t * (3 - 2 * t))
            self.needsDisplay = true
        }
        scrollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func draw(_ dirtyRect: NSRect) {
        // Use the same font, baseline and left inset in both states.
        // Never switch from the native button renderer to a custom renderer on hover.
        let text = fullText
        let rect = bounds.insetBy(dx: 3, dy: 0)
        guard rect.width > 0 else { return }
        let y = bounds.midY - text.size().height / 2
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        // Draw the identical, unmodified glyph run in every state.
        // Hover changes only its horizontal translation; clipping stays fixed.
        text.draw(at: NSPoint(x: rect.minX - offset, y: y))
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class SeekSlider: NSSlider {
    var isScrubbing = false
    var onPreview: ((Double) -> Void)?
    var onCommit: ((Double) -> Void)?
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isScrubbing = true
        super.mouseDown(with: event)
        isScrubbing = false
        onCommit?(doubleValue)
    }
    @objc func changed() {
        onPreview?(doubleValue)
        if !isScrubbing { onCommit?(doubleValue) }
    }
}

final class NowPlayingController: NSViewController {
    private let artwork = NSImageView()
    private let song = NSTextField(wrappingLabelWithString: "")
    private let artist = NSTextField(labelWithString: "")
    private let previous = NSButton()
    private let toggle = NSButton()
    private let next = NSButton()
    private let progress = SeekSlider()
    private let elapsed = NSTextField(labelWithString: "")
    private let remaining = NSTextField(labelWithString: "")
    var onCommand: ((Int) -> Void)?
    var onSeek: ((Double) -> Void)?
    private var seekPending: (position: Double, deadline: Date)?
    private var track: Track?
    private var lastArtwork: String?
    private var displayedPlaying = false
    private var songHeight: NSLayoutConstraint?
    var onResize: ((NSSize) -> Void)?
    private var currentTitle: String?
    private var positionTimer: Timer?
    private var anchorPosition: Double = 0
    private var anchorUptime: TimeInterval = 0
    private var clockRate: Double = 0
    private var lastSampleKey: String?
    private var lastTrackKey: String?
    private let timestampParser: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let fallbackTimestampParser = ISO8601DateFormatter()
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 190))
        artwork.imageScaling = .scaleProportionallyUpOrDown
        artwork.wantsLayer = true
        artwork.layer?.cornerRadius = 8
        artwork.layer?.masksToBounds = true
        artwork.widthAnchor.constraint(equalToConstant: 92).isActive = true
        artwork.heightAnchor.constraint(equalToConstant: 92).isActive = true
        song.font = .systemFont(ofSize: 14, weight: .semibold)
        song.isEditable = false
        song.isSelectable = false
        song.refusesFirstResponder = true
        song.maximumNumberOfLines = 0
        song.lineBreakMode = .byWordWrapping
        song.cell?.wraps = true
        song.cell?.isScrollable = false
        song.preferredMaxLayoutWidth = 200
        song.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let height = song.heightAnchor.constraint(equalToConstant: 18)
        height.isActive = true
        songHeight = height
        artist.isSelectable = false
        artist.refusesFirstResponder = true
        artist.textColor = .secondaryLabelColor
        artist.font = .systemFont(ofSize: 11)
        artist.lineBreakMode = .byTruncatingTail
        let details = NSStackView(views: [song, artist])
        details.orientation = .vertical
        details.alignment = .leading
        details.spacing = 4
        let header = NSStackView(views: [artwork, details])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 12
        details.widthAnchor.constraint(equalToConstant: 200).isActive = true
        for (button, symbol, action) in [(previous, "backward.end.fill", #selector(goPrevious)), (toggle, "play.fill", #selector(playPause)), (next, "forward.end.fill", #selector(goNext))] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.target = self
            button.action = action
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
        let controls = NSStackView(views: [previous, toggle, next])
        controls.orientation = .horizontal
        controls.spacing = 18
        controls.distribution = .fillEqually
        controls.widthAnchor.constraint(equalToConstant: 156).isActive = true
        progress.sliderType = .linear
        progress.minValue = 0
        progress.maxValue = 1
        progress.controlSize = .small
        progress.isContinuous = true
        progress.target = progress
        progress.action = #selector(SeekSlider.changed)
        progress.setAccessibilityLabel("Playback position")
        progress.onPreview = { [weak self] value in self?.showPosition(value) }
        progress.onCommit = { [weak self] value in
            guard let self, self.track?.supports(24) == true else { return }
            self.seekPending = (value, Date().addingTimeInterval(2))
            self.anchorPosition = value
            self.anchorUptime = ProcessInfo.processInfo.systemUptime
            self.showPosition(value)
            self.onSeek?(value)
        }
        progress.widthAnchor.constraint(equalToConstant: 304).isActive = true
        let times = NSStackView(views: [elapsed, remaining])
        times.orientation = .horizontal
        times.distribution = .equalSpacing
        times.widthAnchor.constraint(equalToConstant: 304).isActive = true
        for label in [elapsed, remaining] {
            label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
            label.textColor = .secondaryLabelColor
        }
        // Center the controls in a full-width row independently of the title and slider.
        let controlsRow = NSView()
        controlsRow.translatesAutoresizingMaskIntoConstraints = false
        controls.translatesAutoresizingMaskIntoConstraints = false
        controlsRow.addSubview(controls)
        NSLayoutConstraint.activate([
            controlsRow.widthAnchor.constraint(equalToConstant: 304),
            controlsRow.heightAnchor.constraint(equalToConstant: 26),
            controls.centerXAnchor.constraint(equalTo: controlsRow.centerXAnchor),
            controls.centerYAnchor.constraint(equalTo: controlsRow.centerYAnchor)
        ])
        let root = NSStackView(views: [header, controlsRow, progress, times])
        root.orientation = .vertical
        root.alignment = .centerX
        root.widthAnchor.constraint(equalToConstant: 304).isActive = true
        root.spacing = 8
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 12)
        ])
    }
    func update(_ track: Track?, playingOverride: Bool? = nil) {
        _ = view
        self.track = track
        let title = track?.title ?? "Nothing playing"
        if currentTitle != title {
            currentTitle = title
            song.stringValue = title
            let measured = song.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 200, height: 10000)).height ?? 18
            let height = max(18, ceil(measured) + 2)
            songHeight?.constant = height
            let size = NSSize(width: 340, height: max(190, 98 + height + 22))
            view.frame.size = size
            onResize?(size)
        }
        artist.stringValue = track?.artist ?? ""
        if track?.artworkData != lastArtwork || artwork.image == nil {
            lastArtwork = track?.artworkData
            artwork.image = lastArtwork.flatMap { Data(base64Encoded: $0) }.flatMap { NSImage(data: $0) }
                ?? NSImage(systemSymbolName: "music.note", accessibilityDescription: "No artwork")
        }
        previous.isEnabled = track?.supports(5) ?? false
        next.isEnabled = track?.supports(4) ?? false
        setPlayback(playingOverride ?? (track?.playing == true))
        let position = max(0, track?.elapsedTime ?? 0)
        let total = max(0, track?.duration ?? 0)
        progress.isEnabled = total > 0 && total.isFinite && track?.supports(24) == true
        guard !progress.isScrubbing else { return }
        progress.maxValue = total.isFinite && total > 0 ? total : 1
        let key = track.map { $0.contentItemIdentifier ?? $0.label }
        let changedTrack = key != lastTrackKey
        if changedTrack {
            seekPending = nil
            lastSampleKey = nil
            lastTrackKey = key
        }
        let sampleKey = track.map { "\($0.timestamp ?? "")|\($0.elapsedTime ?? 0)|\($0.playing ?? false)" }
        let uptime = ProcessInfo.processInfo.systemUptime
        let rate = track?.playbackRate ?? 1
        clockRate = displayedPlaying && rate.isFinite && rate > 0 ? rate : (displayedPlaying ? 1 : 0)
        if let pending = seekPending {
            if abs(position - pending.position) < 3 || Date() >= pending.deadline {
                seekPending = nil
                lastSampleKey = nil
            }
        }
        if seekPending == nil && (sampleKey != lastSampleKey || changedTrack || track == nil) {
            var age: TimeInterval = 0
            if track?.playing == true, let stamp = track?.timestamp,
               let date = timestampParser.date(from: stamp) ?? fallbackTimestampParser.date(from: stamp) {
                age = max(0, Date().timeIntervalSince(date))
            }
            anchorPosition = position + age * (track?.playing == true ? max(0, rate) : 0)
            anchorUptime = uptime
            lastSampleKey = sampleKey
        }
        tickPosition()
    }
    override func viewDidAppear() {
        super.viewDidAppear()
        positionTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tickPosition() }
        positionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        tickPosition()
    }
    override func viewDidDisappear() {
        super.viewDidDisappear()
        positionTimer?.invalidate()
        positionTimer = nil
    }
    private func estimatedPosition() -> Double {
        let value = anchorPosition + max(0, ProcessInfo.processInfo.systemUptime - anchorUptime) * clockRate
        let total = track?.duration ?? 0
        return max(0, total.isFinite && total > 0 ? min(total, value) : value)
    }
    private func tickPosition() {
        guard !progress.isScrubbing else { return }
        let value = estimatedPosition()
        progress.doubleValue = min(progress.maxValue, value)
        showPosition(value)
    }
    private func showPosition(_ position: Double) {
        let total = max(0, track?.duration ?? 0)
        elapsed.stringValue = format(position)
        remaining.stringValue = total > 0 ? "−" + format(max(0, total - position)) : ""
    }
    func setPlayback(_ playing: Bool) {
        if displayedPlaying != playing {
            anchorPosition = estimatedPosition()
            anchorUptime = ProcessInfo.processInfo.systemUptime
            let rate = track?.playbackRate ?? 1
            clockRate = playing ? (rate.isFinite && rate > 0 ? rate : 1) : 0
        }
        displayedPlaying = playing
        toggle.isEnabled = track?.supports(2) == true || track?.supports(playing ? 1 : 0) == true
        toggle.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: "Play or pause")
    }
    private func format(_ value: Double) -> String {
        guard value.isFinite, value >= 0, value < Double(Int.max) else { return "0:00" }
        let seconds = Int(value)
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    @objc private func goPrevious() { onCommand?(5) }
    @objc private func goNext() { onCommand?(4) }
    @objc private func playPause() { onCommand?(track?.supports(2) == true ? 2 : (displayedPlaying ? 1 : 0)) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let media = MediaController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let stack = NSStackView()
    private let leadingSeparator = NSBox()
    private let trailingSeparator = NSBox()
    private let titleButton = MarqueeButton()
    private let popover = NSPopover()
    private let nowPlaying = NowPlayingController()
    private let previous = NSButton()
    private let toggle = NSButton()
    private let next = NSButton()
    private var timer: Timer?
    private var refreshing = false
    private var pendingPlayback: (playing: Bool, deadline: Date)?
    private var playbackGeneration = 0
    private var track: Track?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        guard let host = item.button else { return }
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 4),
            stack.centerYAnchor.constraint(equalTo: host.centerYAnchor)
        ])
        titleButton.isBordered = false
        titleButton.font = .menuBarFont(ofSize: 13)
        titleButton.lineBreakMode = .byTruncatingTail
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 340, height: 190)
        popover.contentViewController = nowPlaying
        nowPlaying.onResize = { [weak self] size in self?.popover.contentSize = size }
        nowPlaying.onSeek = { [weak self] seconds in
            self?.media.seek(seconds) { [weak self] result in
                if let result { self?.render(result) }
            }
        }
        nowPlaying.onCommand = { [weak self] id in
            if (0...2).contains(id) { self?.togglePlayback() }
            else { self?.media.command(id) { [weak self] in self?.render($0) } }
        }
        titleButton.target = self
        titleButton.action = #selector(showMenu)
        configureSeparator(leadingSeparator)
        stack.addArrangedSubview(titleButton)
        configure(previous, symbol: "backward.end.fill", action: #selector(previousTrack), label: "Previous")
        configure(toggle, symbol: "play.fill", action: #selector(togglePlayback), label: "Play or pause")
        configure(next, symbol: "forward.end.fill", action: #selector(nextTrack), label: "Next")
        configureSeparator(trailingSeparator)
        render(nil)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func configureSeparator(_ separator: NSBox) {
        separator.boxType = .custom
        separator.borderWidth = 0
        separator.fillColor = NSColor.labelColor.withAlphaComponent(0.25)
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 16).isActive = true
        stack.addArrangedSubview(separator)
    }

    private func configure(_ button: NSButton, symbol: String, action: Selector, label: String) {
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.toolTip = label
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        stack.addArrangedSubview(button)
    }

    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        media.refresh { [weak self] track in
            self?.refreshing = false
            self?.render(track)
        }
    }

    private func render(_ track: Track?) {
        self.track = track
        let label = track?.label ?? ""
        let hasTrack = !label.isEmpty
        let display = hasTrack ? label : (media.available ? "♫" : "MediaBar ⚠")
        if titleButton.title != display { titleButton.title = display }
        titleButton.toolTip = hasTrack ? nil : "MediaBar"
        if let pending = pendingPlayback,
           Date() >= pending.deadline {
            pendingPlayback = nil
        }
        let playing = pendingPlayback?.playing ?? (track?.playing == true)
        if popover.isShown { nowPlaying.update(track, playingOverride: playing) }
        leadingSeparator.isHidden = !hasTrack
        trailingSeparator.isHidden = !hasTrack
        previous.isHidden = !hasTrack
        toggle.isHidden = !hasTrack
        next.isHidden = !hasTrack
        previous.isEnabled = track?.supports(5) ?? false
        next.isEnabled = track?.supports(4) ?? false
        updatePlaybackIcon(playing)
        let width = min(250, max(24, titleButton.intrinsicContentSize.width))
        titleButton.frame.size.width = width
        // Explicit width keeps very long titles from expanding the menu bar.
        titleButton.constraints.filter { $0.firstAttribute == .width }.forEach { $0.isActive = false }
        titleButton.widthAnchor.constraint(equalToConstant: width).isActive = true
        item.length = width + (hasTrack ? 100 : 8)
    }

    @objc private func previousTrack() { media.command(5) { [weak self] in self?.render($0) } }
    @objc private func nextTrack() { media.command(4) { [weak self] in self?.render($0) } }
    @objc private func togglePlayback() {
        guard let track else { return }
        let current = pendingPlayback?.playing ?? (track.playing == true)
        let desired = !current
        let explicitID = desired ? 0 : 1
        let id = track.supports(explicitID) ? explicitID : 2
        guard track.supports(id) else { return }
        playbackGeneration += 1
        let generation = playbackGeneration
        pendingPlayback = (desired, Date().addingTimeInterval(2))
        updatePlaybackIcon(desired)
        if popover.isShown { nowPlaying.setPlayback(desired) }
        media.command(id) { [weak self] result in
            guard let self, self.playbackGeneration == generation else { return }
            if result?.playing == desired {
                self.pendingPlayback = nil
            }
            if let result { self.render(result) }
            // Some players publish updated metadata after the command returns.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.playbackGeneration == generation else { return }
                self.refresh()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self, self.playbackGeneration == generation else { return }
                self.pendingPlayback = nil
                self.refresh()
                self.render(self.track)
            }
        }
    }
    private func updatePlaybackIcon(_ playing: Bool) {
        toggle.isEnabled = track?.supports(2) == true || track?.supports(playing ? 1 : 0) == true
        toggle.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: "Play or pause")
    }
    @objc private func showMenu() {
        let menu = NSMenu()
        if track != nil {
            if popover.isShown { popover.performClose(nil) }
            else {
                nowPlaying.update(track, playingOverride: pendingPlayback?.playing)
                popover.show(relativeTo: titleButton.bounds, of: titleButton, preferredEdge: .minY)
            }
            return
        }
        let info = NSMenuItem(title: track?.label ?? (media.available ? "Nothing playing" : "Install media-control with Homebrew"), action: nil, keyEquivalent: "")
        menu.addItem(info)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit MediaBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: titleButton)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
