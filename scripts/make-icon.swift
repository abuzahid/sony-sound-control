// Draws the app icon: swift scripts/make-icon.swift OUT.iconset
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let px = points * scale, s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: s); t.concat()
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.03, green: 0.47, blue: 0.52, alpha: 1), ending: NSColor(srgbRed: 0.01, green: 0.24, blue: 0.30, alpha: 1))!.draw(in: tile, angle: -90)
    NSColor.white.set()
    let band = NSBezierPath(); band.lineWidth = 46; band.lineCapStyle = .round
    band.appendArc(withCenter: NSPoint(x: 512, y: 500), radius: 236, startAngle: 0, endAngle: 180); band.stroke()
    for x: CGFloat in [232, 700] { NSBezierPath(roundedRect: NSRect(x: x, y: 300, width: 92, height: 220), xRadius: 44, yRadius: 44).fill() }
    for (i, h) in [90, 190, 130].enumerated() as EnumeratedSequence<[CGFloat]> {
        NSBezierPath(roundedRect: NSRect(x: 420 + CGFloat(i) * 72, y: 410 - h / 2, width: 40, height: h), xRadius: 20, yRadius: 20).fill()
    }
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
