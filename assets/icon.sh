#!/bin/sh
# Rigenera AppIcon.icns da logo.svg (macOS, margine standard 824 su 1024).
set -e
cd "$(dirname "$0")"
tmp=$(mktemp -d); mkdir "$tmp/AppIcon.iconset"
cat > "$tmp/render.swift" <<'S'
import AppKit
let logo = NSImage(contentsOfFile: CommandLine.arguments[1])!
let folder = CommandLine.arguments[2]
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let side = CGFloat(n) * 824 / 1024, margin = (CGFloat(n) - side) / 2
        logo.draw(in: NSRect(x: margin, y: margin, width: side, height: side))
        NSGraphicsContext.current?.flushGraphics()
        try! rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(folder)/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
    }
}
S
swift "$tmp/render.swift" logo.svg "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o AppIcon.icns
cp "$tmp/AppIcon.iconset/icon_512x512@2x.png" "${PREVIEW:-/dev/null}" 2>/dev/null || true
