// Draw the original folded play mark in system colors at each required scale.
import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let set = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
    func render(_ size: Int, tile: Bool) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        cg.scaleBy(x: CGFloat(size)/100, y: CGFloat(size)/100)
        func gradient(_ shape: NSBezierPath, _ colors: [NSColor], _ angle: CGFloat) {
            NSGradient(colors: colors.map { $0.usingColorSpace(.sRGB)! })!.draw(in: shape, angle: angle)
        }
        func stroke(_ path: NSBezierPath, _ opacity: CGFloat) {
            NSColor.white.withAlphaComponent(opacity).setStroke()
            path.lineWidth = 0.7
            path.stroke()
        }
        if tile {
            let tilePath = NSBezierPath(roundedRect: NSRect(x: 9.5, y: 9.5, width: 81, height: 81),
                                        xRadius: 18.5, yRadius: 18.5)
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: -CGFloat(size)*0.018),
                         blur: CGFloat(size)*0.028, color: NSColor.black.withAlphaComponent(0.29).cgColor)
            NSColor.white.setFill()
            tilePath.fill()
            cg.restoreGState()
            gradient(tilePath, [.white.blended(withFraction: 0.13, of: .systemBlue)!, .white], 90)
            stroke(tilePath, 0.95)
            cg.translateBy(x: 13.5, y: 14)
            cg.scaleBy(x: 0.72, y: 0.72)
        }
        let mark = NSBezierPath()
        mark.move(to: .init(x: 12, y: 17))
        mark.line(to: .init(x: 12, y: 83))
        mark.curve(to: .init(x: 31, y: 94), controlPoint1: .init(x: 12, y: 94.5), controlPoint2: .init(x: 21, y: 100))
        mark.line(to: .init(x: 88, y: 61))
        mark.curve(to: .init(x: 88, y: 39), controlPoint1: .init(x: 98.5, y: 55), controlPoint2: .init(x: 98.5, y: 45))
        mark.line(to: .init(x: 31, y: 6))
        mark.curve(to: .init(x: 12, y: 17), controlPoint1: .init(x: 21, y: 0), controlPoint2: .init(x: 12, y: 5.5))
        mark.close()
        let hole = NSBezierPath()
        hole.move(to: .init(x: 37, y: 36))
        hole.line(to: .init(x: 37, y: 64))
        hole.curve(to: .init(x: 42, y: 67), controlPoint1: .init(x: 37, y: 67), controlPoint2: .init(x: 39.5, y: 68.5))
        hole.line(to: .init(x: 66, y: 53))
        hole.curve(to: .init(x: 66, y: 47), controlPoint1: .init(x: 69, y: 51.5), controlPoint2: .init(x: 69, y: 48.5))
        hole.line(to: .init(x: 42, y: 33))
        hole.curve(to: .init(x: 37, y: 36), controlPoint1: .init(x: 39.5, y: 31.5), controlPoint2: .init(x: 37, y: 33))
        hole.close()
        mark.append(hole)
        mark.windingRule = .evenOdd
        if tile {
            cg.saveGState()
            cg.setShadow(offset: .init(width: 0, height: -CGFloat(size)*0.016), blur: CGFloat(size)*0.030,
                         color: NSColor.systemIndigo.withAlphaComponent(0.45).cgColor)
            NSColor.systemBlue.setFill()
            mark.fill()
            cg.restoreGState()
        }
        cg.saveGState()
        mark.addClip()
        gradient(mark, [.systemIndigo, .systemBlue], 45)
        let left = NSBezierPath()
        left.move(to: .init(x: 37, y: 36))
        left.curve(to: .init(x: 46, y: 35.2), controlPoint1: .init(x: 37, y: 31), controlPoint2: .init(x: 40, y: 31.8))
        left.line(to: .init(x: 7, y: 12.5))
        left.line(to: .init(x: 7, y: 95))
        left.line(to: .init(x: 37, y: 95))
        left.close()
        gradient(left, [.systemBlue, .systemCyan], 95)
        let upper = NSBezierPath()
        upper.move(to: .init(x: 12, y: 73))
        upper.curve(to: .init(x: 28, y: 75), controlPoint1: .init(x: 12, y: 78), controlPoint2: .init(x: 20, y: 80))
        upper.line(to: .init(x: 66, y: 53))
        upper.curve(to: .init(x: 64, y: 45.8), controlPoint1: .init(x: 70, y: 50.7), controlPoint2: .init(x: 68, y: 48))
        upper.line(to: .init(x: 96, y: 64.3))
        upper.line(to: .init(x: 96, y: 100))
        upper.line(to: .init(x: 12, y: 100))
        upper.close()
        gradient(upper, [.systemTeal, .systemCyan, .systemBlue], -35)
        stroke(upper, 0.36)
        stroke(mark, 0.5)
        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])!
    }
    for scale in 1...2 {
        let suffix = scale == 1 ? "" : "@2x"
        for base in [16,32,128,256,512] {
            let name = "icon_\(base)x\(base)\(suffix).png"
            try! render(base * scale, tile: true).write(to: set.appendingPathComponent(name))
        }
        try! render(128 * scale, tile: false).write(to: folder.appendingPathComponent("Mark\(suffix).png"))
    }
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["--convert", "icns", set.path, "-o", folder.appendingPathComponent("AppIcon.icns").path]
try task.run()
task.waitUntilExit()
exit(task.terminationStatus)
