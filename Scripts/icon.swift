import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        let factor = CGFloat(pixels) / 100
        ctx.cgContext.scaleBy(x: factor, y: factor)
        let tile = NSBezierPath(roundedRect: CGRect(x: 8,y: 8,width: 84,height: 84), xRadius: 19,yRadius: 19)
        NSGradient(starting: NSColor(srgbRed: 0.1,green: 0.18,blue: 0.65,alpha: 1),
                   ending: NSColor(srgbRed: 0.1,green: 0.73,blue: 1,alpha: 1))!.draw(in: tile, angle: 70)
        for (index,x) in [22,42,62].enumerated() {
            NSColor.white.withAlphaComponent(index == 1 ? 1 : 0.65).setFill()
            let h = index == 1 ? 56 : 42
            NSBezierPath(roundedRect: CGRect(x: x,y: 50-h/2,width: 16,height: h),xRadius: 4,yRadius: 4).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
