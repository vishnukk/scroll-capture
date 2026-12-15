import AppKit
import ScrollStitch
import UniformTypeIdentifiers

@main
@MainActor
private final class ScrollCaptureApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Phase { case idle, selecting, starting, scrolling, finishing, ready, saving }

    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let picker = RegionPicker()
    private var phase = Phase.idle { didSet { refreshIcon() } }
    private var alignment = Stitcher.Update.unchanged { didSet { refreshIcon() } }
    private var outline: RegionOutline?
    private var session: DisplayCapture?
    private var sessionID: UUID?
    private var image: CaptureImage?

    static func main() {
        let app = NSApplication.shared
        let delegate = ScrollCaptureApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu(title: "Scroll Capture")
        menu.delegate = self
        status.menu = menu
        refreshIcon()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        switch phase {
        case .idle:
            add("Select Region…", action: #selector(selectRegion), to: menu)
        case .selecting:
            add("Cancel Selection", action: #selector(cancelSelection), to: menu)
        case .starting:
            add("Starting Capture…", to: menu)
        case .scrolling:
            switch alignment {
            case .noOverlap: add("Scroll back toward the last captured area", to: menu)
            case .limitReached: add("Image size limit reached", to: menu)
            default: add("Scroll the selected area", to: menu)
            }
            add("Finish and Save…", action: #selector(finishAndSave), to: menu)
            add("Cancel Capture", action: #selector(cancelCapture), to: menu)
        case .finishing:
            add("Finishing Capture…", to: menu)
        case .ready:
            if let image { add("\(image.width) × \(image.height) pixels", to: menu) }
            add("Save Screenshot…", action: #selector(save), to: menu)
            add("Discard Screenshot", action: #selector(discard), to: menu)
        case .saving:
            add("Saving Screenshot…", to: menu)
        }
        menu.addItem(.separator())
        add("Quit Scroll Capture", action: #selector(NSApplication.terminate(_:)), target: NSApp, to: menu)
    }

    private func add(_ title: String, action: Selector? = nil, target: AnyObject? = nil, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        menu.addItem(item)
    }

    private func refreshIcon() {
        let symbol: String
        let description: String
        switch phase {
        case .starting, .scrolling:
            if alignment == .noOverlap || alignment == .limitReached {
                symbol = "exclamationmark.circle.fill"
                description = alignment == .noOverlap
                    ? "Scroll Capture needs overlap. Scroll back toward the last captured area."
                    : "Scroll Capture reached the image size limit."
            } else {
                symbol = "record.circle"
                description = "Scroll Capture in progress"
            }
        case .ready:
            symbol = "arrow.down.circle"
            description = "Scroll Capture screenshot ready to save"
        default:
            symbol = "viewfinder"
            description = "Scroll Capture"
        }
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        status.button?.toolTip = description
    }

    @objc private func selectRegion() {
        guard phase == .idle else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Allow Screen Recording"
            alert.informativeText = "Enable Scroll Capture in Privacy & Security → Screen & System Audio Recording. Then reopen Scroll Capture."
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return
        }

        phase = .selecting
        picker.show { [weak self] region in
            guard let self else { return }
            if let region {
                self.start(region)
            } else {
                self.phase = .idle
            }
        }
    }

    @objc private func cancelSelection() { picker.finish(nil) }

    private func start(_ region: CaptureRegion) {
        phase = .starting
        alignment = .unchanged
        let outline = RegionOutline(region: region)
        outline.orderFrontRegardless()
        self.outline = outline
        let id = UUID()
        sessionID = id
        let capture = DisplayCapture { [weak self] update in
            guard let self, self.sessionID == id else { return }
            self.alignment = update
        } failed: { [weak self] error in
            guard let self, self.sessionID == id else { return }
            self.end(keepImage: true, error: error)
        }
        session = capture
        Task {
            do {
                try await capture.start(region: region)
                if sessionID == id { phase = .scrolling }
            } catch {
                if sessionID == id { end(keepImage: false, error: error) }
            }
        }
    }

    @objc private func finishAndSave() { end(keepImage: true) }
    @objc private func cancelCapture() { end(keepImage: false) }

    private func end(keepImage: Bool, error: Error? = nil) {
        guard let session, sessionID != nil else { return }
        sessionID = nil
        phase = .finishing
        outline?.orderOut(nil)
        outline = nil
        Task {
            let result = await session.stop()
            self.session = nil
            if keepImage, let result {
                image = result
                phase = .ready
                if let error { showError(error, title: "Capture stopped early") }
                save()
            } else {
                phase = .idle
                if let error {
                    showError(error, title: "Capture stopped")
                } else if keepImage {
                    showError(CaptureError.noFrames, title: "No screenshot captured")
                }
            }
        }
    }

    @objc private func save() {
        guard phase == .ready, let image else { return }
        phase = .saving
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.title = "Save Scrolling Screenshot"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Scrolling Screenshot.png"
        panel.begin { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else {
                self.phase = .ready
                return
            }
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) { try PNGWriter.write(image, to: url) }.value
                    self.image = nil
                    self.phase = .idle
                } catch {
                    self.phase = .ready
                    self.showError(error, title: "Couldn’t save screenshot")
                }
            }
        }
    }

    @objc private func discard() {
        image = nil
        phase = .idle
    }

    private func showError(_ error: Error, title: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
