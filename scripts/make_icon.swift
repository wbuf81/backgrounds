// Draws the app icon: a dark rounded square holding a 2x2 mosaic of theme colors.
// Usage: swift make_icon.swift <out.iconset dir>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let colors = ["#88c0d0", "#7aa2f7", "#d8a657", "#c4a7e7"].map { hex -> NSColor in
    let v = Int(hex.dropFirst(), radix: 16)!
    return NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                   blue: CGFloat(v & 255) / 255, alpha: 1)
}

func render(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size), inset = s * 0.1, body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x17 / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225).fill()
    let pad = body.width * 0.14, gap = body.width * 0.04
    let tile = (body.width - 2 * pad - gap) / 2
    for i in 0..<4 {
        let x = body.minX + pad + CGFloat(i % 2) * (tile + gap)
        let y = body.minY + pad + CGFloat(1 - i / 2) * (tile + gap)
        colors[i].setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: tile, height: tile), xRadius: tile * 0.18, yRadius: tile * 0.18).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
