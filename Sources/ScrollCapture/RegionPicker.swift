import AppKit

struct CaptureRegion {
    let displayID: CGDirectDisplayID
    let rect: CGRect
    let scale: CGFloat
    let displayFrame: CGRect

    var screenRect: CGRect {
        // The picker and ScreenCaptureKit use a top-left origin. AppKit windows use bottom-left.
        CGRect(x: displayFrame.minX + rect.minX, y: displayFrame.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }
}

@MainActor
final class RegionPicker {
    private var panels = [SelectionPanel]()
    private var completion: ((CaptureRegion?) -> Void)?

    func show(completion: @escaping (CaptureRegion?) -> Void) {
        self.completion = completion
        for screen in NSScreen.screens {
            guard let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            else { continue }

            let panel = SelectionPanel(
                contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            panel.setFrame(screen.frame, display: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.completed = { [weak self] rect in
                self?.finish(rect.map {
                    CaptureRegion(displayID: displayID, rect: $0, scale: screen.backingScaleFactor,
                                  displayFrame: screen.frame)
                })
            }
            panel.contentView = view
            panel.initialFirstResponder = view
            panels.append(panel)
            panel.orderFrontRegardless()
        }

        let mouse = NSEvent.mouseLocation
        if let panel = panels.first(where: { $0.frame.contains(mouse) }) ?? panels.first {
            panel.makeKey()
        } else {
            finish(nil)
        }
    }

    func finish(_ region: CaptureRegion?) {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        let callback = completion
        completion = nil
        callback?(region)
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    var completed: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var selection: CGRect?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        start = convert(event.locationInWindow, from: nil)
        selection = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        selection = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(start.x - end.x), height: abs(start.y - end.y)
        ).intersection(bounds).integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        if let selection, selection.width >= 48, selection.height >= 80 {
            completed?(selection)
        } else {
            start = nil
            selection = nil
            needsDisplay = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1B}" {
            completed?(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { completed?(nil) }

    override func rightMouseDown(with event: NSEvent) { completed?(nil) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.38).setFill()
        let shade = NSBezierPath(rect: bounds)
        if let selection { shade.appendRect(selection) }
        shade.windingRule = .evenOdd
        shade.fill()

        if let selection {
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: -1, dy: -1))
            border.lineWidth = 2
            border.stroke()
        } else {
            let text = NSAttributedString(
                string: "Drag to select the scrolling area   ·   Esc to cancel",
                attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                             .foregroundColor: NSColor.white]
            )
            let size = text.size()
            let rect = CGRect(x: (bounds.width - size.width) / 2, y: 62, width: size.width, height: size.height)
            NSColor.black.withAlphaComponent(0.84).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: -16, dy: -10), xRadius: 12, yRadius: 12).fill()
            text.draw(in: rect)
        }
    }
}
