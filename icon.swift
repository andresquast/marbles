// Draws the app icon, a glass marble. Run: swift icon.swift && iconutil -c icns Marbles.iconset
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw() {   // on a 1024 canvas
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(colors: [color(0xFBF7EF), color(0xE6DED0)])!.draw(in: tile, angle: -90)

    let ball = NSRect(x: 232, y: 244, width: 560, height: 560)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -26)
    shadow.shadowBlurRadius = 44
    shadow.set()
    color(0x1D4E89).setFill()
    NSBezierPath(ovalIn: ball).fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(ovalIn: ball).addClip()
    NSGradient(colors: [color(0x5FB7D9), color(0x1D4E89), color(0x0E2449)])!
        .draw(in: NSBezierPath(ovalIn: ball), relativeCenterPosition: NSPoint(x: -0.3, y: 0.35))
    // The twist inside the glass.
    for (hex, lift, width) in [(0xF4A63A, 0.0, 74.0), (0xFFF3D6, 66.0, 30.0), (0xD9483B, -62.0, 34.0)] {
        let swirl = NSBezierPath()
        swirl.move(to: NSPoint(x: 212, y: 400 + lift))
        swirl.curve(to: NSPoint(x: 812, y: 620 + lift),
                    controlPoint1: NSPoint(x: 470, y: 250 + lift), controlPoint2: NSPoint(x: 550, y: 770 + lift))
        swirl.lineWidth = width
        swirl.lineCapStyle = .round
        color(hex).setStroke()
        swirl.stroke()
    }
    NSGradient(colors: [color(0xFFFFFF, 0.9), color(0xFFFFFF, 0)])!
        .draw(in: NSBezierPath(ovalIn: NSRect(x: 320, y: 620, width: 190, height: 120)), relativeCenterPosition: .zero)
    NSGraphicsContext.restoreGraphicsState()
}

let folder = URL(fileURLWithPath: "Marbles.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let shrink = NSAffineTransform()
        shrink.scale(by: CGFloat(pixels) / 1024)
        shrink.concat()
        draw()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
