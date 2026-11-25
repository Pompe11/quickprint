import AppKit

// 生成快印 App 图标：圆角渐变底 + 打印机符号
let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func makeIcon(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let s = CGFloat(px)
    let inset = s * 0.085
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let grad = NSGradient(colors: [
        NSColor(srgbRed: 0.32, green: 0.55, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.10, green: 0.32, blue: 0.92, alpha: 1)
    ])!
    grad.draw(in: path, angle: -90)

    // 内部高光
    let sheen = NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2),
                             xRadius: radius, yRadius: radius)
    NSColor.white.withAlphaComponent(0.12).setFill()
    sheen.fill()

    // 打印机符号
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.46, weight: .semibold)
    if let base = NSImage(systemSymbolName: "printer.fill", accessibilityDescription: nil),
       let sym = base.withSymbolConfiguration(cfg) {
        let symSize = sym.size
        let target = NSRect(x: (s - symSize.width) / 2, y: (s - symSize.height) / 2,
                            width: symSize.width, height: symSize.height)
        let tinted = NSImage(size: symSize, flipped: false) { r in
            sym.draw(in: r)
            NSColor.white.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: target)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for size in sizes {
    let rep = makeIcon(size)
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size).png"))
    if size <= 512 {
        let rep2 = makeIcon(size * 2)
        let d2 = rep2.representation(using: .png, properties: [:])!
        try! d2.write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size)@2x.png"))
    }
}
print("iconset ready: \(outDir)")