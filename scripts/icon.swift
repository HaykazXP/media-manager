// Draws the app icon: swift scripts/icon.swift <output.iconset>
import AppKit

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(points * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let box = NSRect(x: 0, y: 0, width: px, height: px).insetBy(dx: px * 0.1, dy: px * 0.1)
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: box, xRadius: px * 0.18, yRadius: px * 0.18).fill()
        let config = NSImage.SymbolConfiguration(pointSize: px * 0.36, weight: .medium).applying(.init(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        symbol.draw(in: NSRect(x: (px - symbol.size.width) / 2, y: (px - symbol.size.height) / 2, width: symbol.size.width, height: symbol.size.height))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }
}
