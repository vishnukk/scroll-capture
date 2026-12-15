import AppKit

@MainActor
final class RegionOutline: NSPanel {
    override var canBecomeKey: Bool { false }

    init(region: CaptureRegion) {
        // Both strokes sit outside the capture rectangle, even before filtering the window.
        let frame = region.screenRect.insetBy(dx: -4, dy: -4)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        setFrame(frame, display: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        contentView = OutlineView(frame: CGRect(origin: .zero, size: frame.size))
    }
}

private final class OutlineView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let border = NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
        NSColor.black.withAlphaComponent(0.8).setStroke()
        border.lineWidth = 4
        border.stroke()
        NSColor.systemBlue.setStroke()
        border.lineWidth = 2
        border.stroke()
    }
}
