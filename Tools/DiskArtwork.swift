// Draw the Finder backdrop at 1x and 2x. Coordinates for text are measured from the top.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let edition = CommandLine.arguments[2]
let width = 660, height = 414
let spaces = NSColorSpace.sRGB
func tint(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

for scale in 1...2 {
    let w = width * scale, h = height * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let stride = rep.bytesPerRow
    let pixels = rep.bitmapData!
    func channel(_ n: Double) -> UInt8 { UInt8(clamping: Int(n.rounded())) }
    // Polar lights reflected across two ridgelines, with a quiet center for Finder labels.
    for i in 0..<w {
        let x = Double(i) / Double(w)
        let arc = 0.15 + 0.52 * x + 0.12 * sin(x * 5.9) - 0.069 * sin(8.2 * x)
        let fold = 0.04 * sin(34 * x) + 0.012 * sin(100 * x)
        let shimmer = 1 + 0.040 * sin(350 * x) + 0.045 * sin(195 * x)
        let far = 0.87 + 0.052 * sin(x * 6.8 - 0.8) + 0.035 * sin(13 * x)
        let near = 0.93 + 0.045 * sin(6.5 * x - 1.8) + 0.018 * cos(18 * x)
        for j in 0..<h {
            let y = Double(j) / Double(h)
            let p = pixels.advanced(by: j * stride + i * 4)
            let mist = exp(-11 * (y - arc) * (y - arc))
            let radius = (x - 0.5) * (x - 0.5)
            let a = (y - arc - fold * 0.5)
            let b = (y - arc - 0.092 - fold)
            let light = (0.07 + 4.5 * radius) * shimmer *
                (0.62 * exp(-abs(a) * (a > 0 ? 47 : 8)) + 0.34 * exp(-abs(b) * (b > 0 ? 29 : 6)))
            let haze = exp(-30 * (y - 0.85) * (y - 0.85))
            // Deterministic subpixel grain reduces banding on large dark gradients.
            let grain = Double((i &* 1723 &+ j &* 75931 &+ i &* j &* 451) & 255) / 150 - 0.85
            var r = 6 + 12 * mist + light * (2 + x * 66) + 16 * haze
            var g = 13 + 19 * mist + light * (180 - 143 * x) + 23 * haze
            var blue = 29 + 36 * mist + light * 167 + 42 * haze
            if y > far { r = 18; g = 32; blue = 62 }
            if y > near { r = 8; g = 17; blue = 36 }
            p[0] = channel(r + grain)
            p[1] = channel(g + grain)
            p[2] = channel(blue + grain)
            p[3] = 255
        }
    }

    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    func center(_ text: String, _ middle: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) {
        let line = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                                    .foregroundColor: color])
        let sz = line.size()
        line.draw(at: NSPoint(x: round((CGFloat(width) - sz.width) / 2),
                              y: round(CGFloat(height) - middle - sz.height / 2)))
    }

    for i in 1...94 {
        let x = CGFloat((i * 657 + i * i * 92) % width)
        let y = CGFloat((i * 211 + i * i * 23) % 315)
        guard x < 92 || x > 568 || (y < 110 && abs(x - 330) > 136) else { continue }
        let d = CGFloat(i % 5 + 2) / 5
        tint(0.83, 0.95, 1, CGFloat(2 + i % 6) / 13).setFill()
        NSBezierPath(ovalIn: NSRect(x: x, y: CGFloat(height) - y, width: d, height: d)).fill()
    }

    center("LznPlayer", 57, 34, .semibold, .white)
    center("用你习惯的方式看。", 96, 15, .regular, tint(0.76, 0.89, 1))
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 291, y: 226))
    arrow.line(to: NSPoint(x: 368, y: 226))
    arrow.move(to: NSPoint(x: 354, y: 240))
    arrow.line(to: NSPoint(x: 368, y: 226))
    arrow.line(to: NSPoint(x: 354, y: 212))
    arrow.lineWidth = 3
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    tint(0.70, 0.92, 1).setStroke()
    arrow.stroke()
    center("将 LznPlayer 拖入「应用程序」", 317, 16, .medium, .white)
    center("Drag LznPlayer to Applications", 342, 13, .regular, tint(0.75, 0.84, 0.97))
    center(edition, 391, 11, .medium, tint(0.71, 0.83, 0.98))
    NSGraphicsContext.restoreGraphicsState()
    let file = scale == 2 ? "Install@2x.png" : "Install.png"
    let result = rep.retagging(with: spaces) ?? rep
    try result.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
}
