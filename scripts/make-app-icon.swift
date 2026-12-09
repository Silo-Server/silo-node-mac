// Makes AppIcon.appiconset from the Silo project icon (silo-branding
// logo/png/silo-project-icon.png, rounded corners already cut): the tile on
// the macOS icon grid (824 of 1024 points, centered) with a soft shadow.
// Usage: swift scripts/make-app-icon.swift <silo-project-icon.png>
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2, let source = NSImage(contentsOfFile: arguments[1]) else {
    FileHandle.standardError.write(Data("usage: swift scripts/make-app-icon.swift <silo-project-icon.png>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appending(path: "../Sources/SiloNode/Assets.xcassets/AppIcon.appiconset").standardized

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let unit = CGFloat(pixels) / 1024
        let tile = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
        if pixels >= 64 {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
            shadow.shadowBlurRadius = 20 * unit
            shadow.shadowOffset = NSSize(width: 0, height: -8 * unit)
            shadow.set()
        }
        source.draw(in: tile, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])?.write(to: output.appending(path: name))
    }
}
print("Wrote \(output.path)")
