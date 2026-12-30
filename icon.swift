// Draws the app icon, a flat marble. Run: swift icon.swift && iconutil -c icns Marbles.iconset
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw() {   // on a 1024 canvas
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    color(0x1C1C1E).setFill()
    tile.fill()

    let ball = NSBezierPath(ovalIn: NSRect(x: 252, y: 252, width: 520, height: 520))
    color(0xF2F2F4).setFill()
    ball.fill()
    NSGraphicsContext.saveGraphicsState()
    ball.addClip()
    // One clean twist inside the marble.
    let swirl = NSBezierPath()
    swirl.move(to: NSPoint(x: 212, y: 400))
    swirl.curve(to: NSPoint(x: 812, y: 624), controlPoint1: NSPoint(x: 470, y: 250), controlPoint2: NSPoint(x: 550, y: 774))
    swirl.lineWidth = 108
    color(0x1D5BBF).setStroke()
    swirl.stroke()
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
