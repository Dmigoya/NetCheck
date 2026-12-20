// Draws the NetCheck app icon and writes AppBundle/AppIcon.icns.
//
//   swift scripts/make-icon.swift
//
// Run it from the project root. The icon is drawn in code on a 1024-point canvas
// (a blue rounded square, a white Wi-Fi mark and a green check badge), so colors
// and shapes can be changed here and the icon regenerated.
import AppKit

let canvas: CGFloat = 1024

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
}

func drawIcon() {
    // Body: the standard macOS icon shape, 824 points inside the 1024 canvas.
    let bodyRect = NSRect(x: 100, y: 100, width: 824, height: 824)
    let body = NSBezierPath(roundedRect: bodyRect, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    color(0.12, 0.36, 0.82).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()

    let gradient = NSGradient(starting: color(0.09, 0.27, 0.72), ending: color(0.22, 0.60, 0.98))
    gradient?.draw(in: body, angle: 90)

    // Wi-Fi mark: a dot and three arcs.
    let origin = NSPoint(x: 512, y: 330)
    NSColor.white.set()
    NSBezierPath(ovalIn: NSRect(x: origin.x - 50, y: origin.y - 50, width: 100, height: 100)).fill()
    for radius in [150, 270, 390] as [CGFloat] {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: origin, radius: radius, startAngle: 45, endAngle: 135)
        arc.lineWidth = 72
        arc.lineCapStyle = .round
        arc.stroke()
    }

    // Check badge, with a ring in the background color to lift it off the arcs.
    let badgeCenter = NSPoint(x: 742, y: 292)
    let badgeRadius: CGFloat = 122
    let ringRect = NSRect(
        x: badgeCenter.x - badgeRadius - 26, y: badgeCenter.y - badgeRadius - 26,
        width: (badgeRadius + 26) * 2, height: (badgeRadius + 26) * 2
    )
    color(0.11, 0.33, 0.79).setFill()
    NSBezierPath(ovalIn: ringRect).fill()

    let badgeRect = NSRect(
        x: badgeCenter.x - badgeRadius, y: badgeCenter.y - badgeRadius,
        width: badgeRadius * 2, height: badgeRadius * 2
    )
    color(0.20, 0.78, 0.35).setFill()
    NSBezierPath(ovalIn: badgeRect).fill()

    let check = NSBezierPath()
    check.move(to: NSPoint(x: badgeCenter.x - 54, y: badgeCenter.y - 2))
    check.line(to: NSPoint(x: badgeCenter.x - 16, y: badgeCenter.y - 40))
    check.line(to: NSPoint(x: badgeCenter.x + 56, y: badgeCenter.y + 42))
    check.lineWidth = 32
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor.white.setStroke()
    check.stroke()
}

func renderPNG(pixels: Int) -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Could not create a \(pixels)px bitmap")
    }
    bitmap.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(pixels) / canvas)
    transform.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode the \(pixels)px icon")
    }
    return png
}

let fileManager = FileManager.default
let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
let output = URL(fileURLWithPath: "AppBundle/AppIcon.icns")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try renderPNG(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fatalError("iconutil failed with status \(iconutil.terminationStatus)")
}
print("Wrote \(output.path)")
