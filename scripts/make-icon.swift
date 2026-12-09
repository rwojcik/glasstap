import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift scripts/make-icon.swift <output.icns>\n".utf8))
    exit(1)
}
let output = URL(filePath: arguments[1])

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
        green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

func drawIcon(in context: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    context.addPath(bodyPath)
    context.setFillColor(color(0x26292D))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    context.drawLinearGradient(
        gradient([color(0x3B4046), color(0x1F2226)]),
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )
    context.restoreGState()

    let display = CGRect(x: 184, y: 314, width: 656, height: 416)
    let displayPath = CGPath(roundedRect: display, cornerWidth: 34, cornerHeight: 34, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0x000000, 0.5))
    context.addPath(displayPath)
    context.setFillColor(color(0x121416))
    context.fillPath()
    context.restoreGState()

    let pane = display.insetBy(dx: 18, dy: 18)
    let panePath = CGPath(roundedRect: pane, cornerWidth: 18, cornerHeight: 18, transform: nil)
    context.saveGState()
    context.addPath(panePath)
    context.clip()
    context.drawLinearGradient(
        gradient([color(0xEEF3F6), color(0xC7D2DA)]),
        start: CGPoint(x: pane.minX, y: pane.maxY),
        end: CGPoint(x: pane.maxX, y: pane.minY),
        options: []
    )

    let highlight = CGMutablePath()
    highlight.move(to: CGPoint(x: pane.minX + 110, y: pane.maxY))
    highlight.addLine(to: CGPoint(x: pane.minX + 280, y: pane.maxY))
    highlight.addLine(to: CGPoint(x: pane.minX + 60, y: pane.minY))
    highlight.addLine(to: CGPoint(x: pane.minX - 110, y: pane.minY))
    highlight.closeSubpath()
    context.addPath(highlight)
    context.setFillColor(color(0xFFFFFF, 0.3))
    context.fillPath()

    let tap = CGPoint(x: pane.minX + pane.width * 0.64, y: pane.minY + pane.height * 0.44)
    func circle(_ radius: CGFloat) -> CGRect {
        CGRect(x: tap.x - radius, y: tap.y - radius, width: radius * 2, height: radius * 2)
    }
    context.setStrokeColor(color(0x23272B, 0.2))
    context.setLineWidth(9)
    context.strokeEllipse(in: circle(122))
    context.setFillColor(color(0x23272B, 0.5))
    context.fillEllipse(in: circle(62))
    context.setStrokeColor(color(0xFFFFFF, 0.95))
    context.setLineWidth(9)
    context.strokeEllipse(in: circle(62))
    context.restoreGState()
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    let context = graphics.cgContext
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(in: context)
    graphics.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "GlassTap-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", output.path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
