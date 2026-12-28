import SwiftUI

/// The design system: paper, ink and glass marbles. See DESIGN.md.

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
    static let card: CGFloat = 18       // cards
    static let radius: CGFloat = 12     // images and banners
    static let hit: CGFloat = 26        // smallest clickable square
    static let column: CGFloat = 720    // widest comfortable reading column
    static let form: CGFloat = 440      // start and live screens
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

    static let paper = adaptive(0xF7F3EC, 0x121826)
    static let card = adaptive(0xFFFFFF, 0x1B2336)
    static let edge = adaptive(0xE7DFD1, 0x2C3751)

    static let cobalt = adaptive(0x1F62A8, 0x78BDF0)
    static let cherry = adaptive(0xC23A2E, 0xFF8275)
    static let amber = adaptive(0x8F5700, 0xF7B955)
    static let teal = adaptive(0x0F7268, 0x5ED3C3)
    static let violet = adaptive(0x6B46B8, 0xB9A0F5)
    static let moss = adaptive(0x47721F, 0xA6D66F)
    static let rose = adaptive(0xAD2F6E, 0xF58FC0)

    /// You are always blue; everyone else keeps the color that goes with their number.
    static func speaker(_ id: String) -> Color {
        guard id != "You" else { return cobalt }
        let others = [amber, teal, violet, cherry, moss, rose]
        let number = Int(id.split(separator: " ").last ?? "") ?? 1
        return others[max(0, number - 1) % others.count]
    }
}

/// A glass marble.
struct Marble: View {
    var color: Color = Theme.cobalt
    var size: CGFloat = 28
    var letter = ""
    var swirl = false

    var body: some View {
        ZStack {
            Circle().fill(color.gradient)
            Circle().fill(RadialGradient(colors: [.clear, .black.opacity(0.35)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: size * 0.2, endRadius: size * 0.75))
            if swirl {
                Swirl().stroke(Color(red: 0.96, green: 0.65, blue: 0.23), style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
                    .clipShape(Circle())
                Swirl().stroke(Color(red: 1, green: 0.95, blue: 0.84), style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round))
                    .offset(y: -size * 0.12)
                    .clipShape(Circle())
            }
            Ellipse().fill(.white.opacity(0.55))
                .frame(width: size * 0.32, height: size * 0.2)
                .blur(radius: size * 0.03)
                .offset(x: -size * 0.14, y: -size * 0.26)
            Text(letter).font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 1, y: 1)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.35), radius: size * 0.14, y: size * 0.1)
        .accessibilityHidden(true)
    }

    private struct Swirl: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX - 2, y: r.height * 0.72))
            p.addCurve(to: CGPoint(x: r.maxX + 2, y: r.height * 0.34),
                       control1: CGPoint(x: r.width * 0.42, y: r.height * 0.98),
                       control2: CGPoint(x: r.width * 0.56, y: r.height * 0.06))
            return p
        }
    }
}

extension View {
    func card(padding: CGFloat = Space.xl) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Metric.card))
            .overlay(RoundedRectangle(cornerRadius: Metric.card).strokeBorder(Theme.edge))
            .shadow(color: .black.opacity(0.07), radius: 14, y: 6)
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

    /// Titles are rounded, like the marbles.
    func display(_ style: Font.TextStyle) -> some View {
        font(.system(style, design: .rounded, weight: .bold))
    }
}

/// Capsule buttons. `filled` is the one obvious action on a screen.
struct PillButton: ButtonStyle {
    var color = Theme.cobalt
    var filled = false
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, color: color, filled: filled, large: large)
    }

    private struct Pill: View {
        let configuration: Configuration
        let color: Color
        let filled: Bool
        let large: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(large ? .title3 : .body, design: .rounded, weight: .semibold))
                .padding(.horizontal, large ? Space.xl : Space.m)
                .padding(.vertical, large ? Space.m : 6)
                .foregroundStyle(filled ? Theme.card : color)
                .background(filled ? color : color.opacity(hovering && enabled ? 0.2 : 0.11), in: Capsule())
                .contentShape(Capsule())
                .brightness(filled && hovering && enabled ? 0.06 : 0)
                .shadow(color: filled && enabled ? color.opacity(0.4) : .clear, radius: 8, y: 4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// A small fact with its icon: date, length, people.
struct Chip: View {
    let text: String
    let icon: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium).monospacedDigit())
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.edge))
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
                .foregroundStyle(kind == .warning ? Theme.amber : Color.secondary)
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
