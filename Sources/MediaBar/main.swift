import AppKit

struct Track: Decodable {
    struct Command: Decodable { let id: Int; let enabled: Bool }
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
            let track = self.run(["get", "--no-artwork"]).flatMap {
                try? JSONDecoder().decode(Track.self, from: $0)
            }
            DispatchQueue.main.async { completion(track) }
        }
    }
    func command(_ id: Int, completion: @escaping (Track?) -> Void) {
        queue.async {
            _ = self.run(["send", String(id)])
            self.refresh(completion)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let media = MediaController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let stack = NSStackView()
    private let leadingSeparator = NSBox()
    private let trailingSeparator = NSBox()
    private let titleButton = NSButton()
    private let previous = NSButton()
    private let toggle = NSButton()
    private let next = NSButton()
    private var timer: Timer?
    private var refreshing = false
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
        titleButton.title = hasTrack ? label : (media.available ? "♫" : "MediaBar ⚠")
        titleButton.toolTip = hasTrack ? label : "MediaBar"
        leadingSeparator.isHidden = !hasTrack
        trailingSeparator.isHidden = !hasTrack
        previous.isHidden = !hasTrack
        toggle.isHidden = !hasTrack
        next.isHidden = !hasTrack
        previous.isEnabled = track?.supports(5) ?? false
        next.isEnabled = track?.supports(4) ?? false
        toggle.isEnabled = track?.supports(2) == true || track?.supports(track?.playing == true ? 1 : 0) == true
        toggle.image = NSImage(systemSymbolName: track?.playing == true ? "pause.fill" : "play.fill", accessibilityDescription: "Play or pause")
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
        let id = track?.supports(2) == true ? 2 : (track?.playing == true ? 1 : 0)
        media.command(id) { [weak self] in self?.render($0) }
    }
    @objc private func showMenu() {
        let menu = NSMenu()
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
