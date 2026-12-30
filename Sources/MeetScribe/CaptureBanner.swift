import AppKit
import SwiftUI

/// A short message over whatever you're looking at, so a shortcut pressed during a call
/// shows that it worked. It takes no clicks and never takes focus from the call.
@MainActor
enum CaptureBanner {
    private static var panel: NSPanel?
    private static var hide: Task<Void, Never>?

    static func show(_ text: String, symbol: String, image: NSImage? = nil) {
        let panel = panel ?? make()
        self.panel = panel
        let view = NSHostingView(rootView: BannerView(text: text, symbol: symbol, image: image))
        panel.contentView = view
        let size = view.fittingSize
        // The screen you're on, which during a call is where the pointer usually is.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height - Space.m,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private static func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.sharingType = .none
        panel.appearance = NSAppearance(named: .aqua)
        return panel
    }
}

struct BannerView: View {
    let text: String
    let symbol: String
    let image: NSImage?

    var body: some View {
        HStack(spacing: Space.m) {
            if let image {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 96, maxHeight: 60).hairline()
            }
            Label(text, systemImage: symbol).font(.headline)
        }
        .padding(Space.m)
        .foregroundStyle(Color.black)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Metric.card))
        .overlay(RoundedRectangle(cornerRadius: Metric.card).strokeBorder(Theme.accent, lineWidth: 2))
        .fixedSize()
    }
}
