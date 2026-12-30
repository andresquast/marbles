import SwiftUI

/// The design system: sea-glass window, white cards and one teal accent. See DESIGN.md.

/// A 4-point scale. Things that belong together sit closer than things that don't.
enum Space {
    static let xs: CGFloat = 4    // parts of one item: a name and its time
    static let s: CGFloat = 8     // controls in a row or form
    static let m: CGFloat = 12    // inside a row or banner
    static let l: CGFloat = 16    // between items
    static let xl: CGFloat = 24   // card padding
    static let xxl: CGFloat = 32  // page margin
}

enum Metric {
    static let radius: CGFloat = 8      // pictures
    static let card: CGFloat = 14       // cards
    static let inspector: CGFloat = 236 // speakers and screenshots, beside the transcript
    static let wide: CGFloat = 700      // detail width that fits the inspector
    static let gap: CGFloat = 12        // window tint showing around cards
    static let hit: CGFloat = 24        // smallest clickable square
    static let column: CGFloat = 720    // widest comfortable reading column
    static let form: CGFloat = 460      // start and live screens
    static let gutter: CGFloat = 64     // the transcript's time column
}

/// One picture per idea.
enum Icon {
    static func shot(inPerson: Bool) -> String { inPerson ? "camera" : "camera.viewfinder" }
    static let call = "video"
    static let inPerson = "person.2"
    static let warning = "exclamationmark.triangle.fill"
}

/// Colors that follow light and dark mode. Text colors are dark enough on paper and light enough on ink.
enum Theme {
    static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let canvas = adaptive(0xE4EEEC, 0x121A19)   // the window behind the cards
    static let panel = adaptive(0xFFFFFF, 0x1E2827)    // cards
    static let edge = adaptive(0xD5E2DF, 0x34423F)

    static let accent = adaptive(0x0A7468, 0x3FB5A7)
    static let record = adaptive(0xC92A33, 0xFF6B60)
    static let warning = adaptive(0x8F5700, 0xF0B44C)

    /// You are always the accent; everyone else keeps the color that goes with their number.
    static func speaker(_ id: String) -> Color {
        guard id != "You" else { return accent }
        let others = [adaptive(0xA3540B, 0xEDAF60), adaptive(0x7440AB, 0xBD9BE8), adaptive(0x1D5BBF, 0x7DB0F8),
                      adaptive(0xA8323F, 0xF08C94), adaptive(0x47691F, 0x9CC46C), adaptive(0x97306A, 0xE18BB8)]
        let number = Int(id.split(separator: " ").last ?? "") ?? 1
        return others[max(0, number - 1) % others.count]
    }
}

/// A speaker's color, always shown beside their name.
struct Dot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
    }
}

extension View {
    /// A card on the tinted window.
    func panel(padding: CGFloat = Space.l) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Metric.card))
    }

    /// The border around pictures.
    func hairline() -> some View {
        clipShape(RoundedRectangle(cornerRadius: Metric.radius))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius).strokeBorder(Theme.edge))
    }

    /// A comfortable click area for a small icon.
    func iconTarget() -> some View {
        frame(width: Metric.hit, height: Metric.hit).contentShape(Rectangle())
    }
}

/// Every inline message. The icon carries the meaning, so color is never the only cue.
struct Notice: View {
    enum Kind { case info, warning }
    let text: String
    var kind = Kind.info

    var body: some View {
        Label {
            Text(text).lineLimit(4).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: kind == .warning ? Icon.warning : "info.circle")
                .foregroundStyle(kind == .warning ? Theme.warning : Color.secondary)
        }
        .font(.caption)
        .foregroundStyle(kind == .warning ? Color.primary : Color.secondary)
    }
}

/// Form row: every label in one column, every control starting on one line.
struct Field<Control: View>: View {
    let label: String
    @ViewBuilder let control: Control

    var body: some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            control.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The native segmented control with an icon and a word in each segment,
/// which SwiftUI's segmented picker can't show.
struct MeetingTypeSwitch: NSViewRepresentable {
    @Binding var inPerson: Bool

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: ["Video call", "In person"], trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed))
        for (i, name) in [Icon.call, Icon.inPerson].enumerated() {
            control.setImage(NSImage(systemSymbolName: name, accessibilityDescription: nil), forSegment: i)
            control.setImageScaling(.scaleProportionallyDown, forSegment: i)
        }
        control.segmentDistribution = .fillEqually
        control.setAccessibilityLabel("Meeting type")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.inPerson = $inPerson
        control.selectedSegment = inPerson ? 1 : 0
    }

    func makeCoordinator() -> Coordinator { Coordinator(inPerson: $inPerson) }

    final class Coordinator: NSObject {
        var inPerson: Binding<Bool>
        init(inPerson: Binding<Bool>) { self.inPerson = inPerson }
        @objc func changed(_ sender: NSSegmentedControl) { inPerson.wrappedValue = sender.selectedSegment == 1 }
    }
}
