// A distinct drag target in System Settings, even beside an older ChronoExplorer.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let unit = CGFloat(pixels) / 100
        context.cgContext.scaleBy(x: unit, y: unit)
        let tile = NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 86, height: 86), xRadius: 20, yRadius: 20)
        NSGradient(
            starting: NSColor(srgbRed: 0.12, green: 0.72, blue: 1, alpha: 1),
            ending: NSColor(srgbRed: 0.13, green: 0.26, blue: 0.87, alpha: 1)
        )?.draw(in: tile, angle: -72)
        NSColor.white.setStroke()
        let face = NSBezierPath(ovalIn: NSRect(x: 21, y: 21, width: 58, height: 58))
        face.lineWidth = 6
        face.stroke()
        let hands = NSBezierPath()
        hands.lineWidth = 6
        hands.lineCapStyle = .round
        hands.lineJoinStyle = .round
        hands.move(to: NSPoint(x: 50, y: 68))
        hands.line(to: NSPoint(x: 50, y: 50))
        hands.line(to: NSPoint(x: 63, y: 43))
        hands.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let url = folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }
}
