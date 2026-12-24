// Draws the app icon: swift make-icon.swift <out.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * s, y: y * s, width: w * s, height: h * s) }
    let tile = NSBezierPath(roundedRect: rect(100, 100, 824, 824), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(white: 0.22, alpha: 1), ending: NSColor(white: 0.08, alpha: 1))!.draw(in: tile, angle: -90)
    let pad = NSBezierPath(roundedRect: rect(212, 300, 600, 424), xRadius: 76 * s, yRadius: 76 * s)
    NSColor(white: 1, alpha: 0.10).setFill(); pad.fill()
    NSGraphicsContext.saveGraphicsState()
    pad.addClip()
    NSColor(red: 0.98, green: 0.72, blue: 0.27, alpha: 1).setFill()
    rect(712, 300, 100, 262).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor(white: 1, alpha: 0.85).setStroke(); pad.lineWidth = 22 * s; pad.stroke()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
